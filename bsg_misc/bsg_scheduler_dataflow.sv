// bsg_scheduler_dataflow
//
// this module implements a scheduler, where a number of items are waiting
// for inputs. currently, one item can be selected, and one item can be
// inserted, per cycle; a wakeup tag wakes up every item that waits for it.
//
// the scheduler critical loop is basically
// a set of input dependencies
//
// <srcA><srcB><dstA>
//
// followed by a trigger output dependence
// which then wakes up subsequent dependence rules
//
// timing
//
// an operation inserted in cycle t is selected in cycle t+1 at the earliest.
//
// a tag on a wakeup port in cycle t wakes up the sources that wait for it,
// including those of an operation inserted in cycle t. so insert_src_tags_v_i
// says which tags had not been broadcast before the cycle of the insertion;
// it should not account for the wakeups of that cycle.
//
// selected_bypass_o says which wakeup port woke up each source of the
// selected operation in the previous cycle, if any; it can select a bypass.
// an operation that is selected later than the cycle after the wakeup gets a
// zero strobe, and must find the value where the older values are (e.g. in a
// register file).
//
// a tag may be on only one wakeup port in a cycle, so the strobe of a source
// has at most one bit set.
//
// selection depends only on registered state, so the wakeup ports may be
// driven from this cycle's selection (e.g. with the destination tag of the
// selected operation, if it takes one cycle), and several schedulers may
// listen to the same wakeup tags.
//


// helper module bsg_scheduler_dataflow_entry
// hardware that tracks a set of input dependence tags
// and signals whether all input tags have been satisfied
//
// outputs which dependences were received in the previous cycle

`include "bsg_defines.sv"

module bsg_scheduler_dataflow_entry #(`BSG_INV_PARAM(tag_width_p)
                                      , `BSG_INV_PARAM(src_tags_p)

                                     // these handle wakeup
                                      , `BSG_INV_PARAM(wakeup_tags_p)
                                     )
  (
  	input clk_i
    , input reset_i
    // write 
    , input we_i
    
    // v= 1 == wait for this tag
    // valid bit usually comes from some kind of scoreboard
    // for a write, it is already 0 for a tag that src_bypass_i wakes up
    , input [src_tags_p-1:0] src_tags_v_i
    , input [src_tags_p-1:0][tag_width_p-1:0] src_tags_i

    // for a write: which wakeup tag, if any, wakes up each source in this cycle
    , input [src_tags_p-1:0][wakeup_tags_p-1:0] src_bypass_i
    
    // 1 == valid
    , input [wakeup_tags_p-1:0] wakeup_tags_v_i
    , input [wakeup_tags_p-1:0][tag_width_p-1:0] wakeup_tags_i
    
    // operation is waiting on something
    , output busy_o
    
    // strobe that indicates an input that was woken up in the previous cycle
    // useful for bypassing; can be input to 1-hot bypass mux

    , output [src_tags_p-1:0][wakeup_tags_p-1:0] bypass_o

    // the tags, as they were written
    , output [src_tags_p-1:0][tag_width_p-1:0] src_tags_o
  );
  
  logic [src_tags_p-1:0][tag_width_p-1:0] src_tags_r, src_tags_n;
  logic [src_tags_p-1:0] src_tags_v_r, src_tags_v_n;
  logic [src_tags_p-1:0][wakeup_tags_p-1:0] bypass_r;

  wire [src_tags_p-1:0][wakeup_tags_p-1:0] tag_match, bypass_n;
  
  always_ff @(posedge clk_i)
	begin
	   src_tags_v_r <= src_tags_v_n;
	   src_tags_r   <= src_tags_n;
	   bypass_r     <= bypass_n;
    end

  assign bypass_o = bypass_r;
  assign src_tags_o = src_tags_r;

  genvar i,j;

  
  for (i = 0; i < src_tags_p; i=i+1)
    begin: rof
      
      for (j = 0; j < wakeup_tags_p; j=j+1)
         begin: rof2
           assign tag_match[i][j] = wakeup_tags_v_i[j] & (src_tags_r[i] == wakeup_tags_i[j]);
         end

      // we only assert the bypass line if there is an actual bypass

      assign bypass_n[i] = we_i ? src_bypass_i[i]
                                : (tag_match[i] & { wakeup_tags_p { src_tags_v_r[i] }});
      
      always_comb
        begin
          if (we_i)
            src_tags_n[i] = src_tags_i[i];
          else
            src_tags_n[i] = src_tags_r[i];
        end

      wire not_matched = ~(|tag_match[i]);
      
      always_comb
        begin
          if (reset_i)
            src_tags_v_n[i] = '0;
          else
            if (we_i)
              src_tags_v_n[i] = src_tags_v_i[i];
            else
              src_tags_v_n[i] = src_tags_v_r[i] & not_matched; 
        end
    end
  
  assign busy_o = (| src_tags_v_r);
  
endmodule


module bsg_scheduler_dataflow #(`BSG_INV_PARAM(els_p)
                               ,`BSG_INV_PARAM(src_tags_p)                     
                               ,`BSG_INV_PARAM(wakeup_tags_p)
                               // as wakeup_tag_p gets large relative to number of tags,
                               // a one hot representation starts to make more sense
                               , `BSG_INV_PARAM(tag_width_p)
                      )
  (
  	input clk_i
    , input reset_i
    
    // for adding something to the scheduler
    , input                                   insert_v_i
    
    // for each tag, a valid bit (1 == wait for this tag) and the tag
    , input [src_tags_p-1:0]                  insert_src_tags_v_i
    , input [src_tags_p-1:0][tag_width_p-1:0] insert_src_tags_i
    
    // whether we were able to allocate the source
    , output                                  insert_src_yumi_o
    
    // this is a one hot vector of the id's, feeds easily into
    // array of metadata or one hot mux
    // it does not depend on insert_v_i, and is zero if there is no space
    
    , output [els_p-1:0]                      insert_allocated_id_one_hot_o

    // for waking up things in the scheduler
    , input [wakeup_tags_p-1:0]                  wakeup_tags_v_i
    , input [wakeup_tags_p-1:0][tag_width_p-1:0] wakeup_tags_i
    
    // can be zero. can use this as input to one-hot-mux
    , output [els_p-1:0]                         selected_operation_one_hot_o

    // whether any operation was selected
    , output                                     selected_operation_v_o
    
    // for each source, which wakeup tag woke it up in the previous cycle; if any
    , output [src_tags_p-1:0][wakeup_tags_p-1:0] selected_bypass_o

    // the source tags of the selected operation, as they were inserted
    // (zero if none is selected), so the parent need not keep a copy
    , output [src_tags_p-1:0][tag_width_p-1:0]   selected_src_tags_o
  );
  

  genvar i, j;
  
  wire [els_p-1:0] busies_lo, active_r_lo;
  wire [els_p-1:0][src_tags_p-1:0][wakeup_tags_p-1:0] selected_bypass_lo;
  wire [els_p-1:0][src_tags_p-1:0][tag_width_p-1:0] src_tags_lo;

  // a source whose tag is on a wakeup port in the cycle of the insertion
  // does not wait for it
  wire [src_tags_p-1:0][wakeup_tags_p-1:0] insert_bypass;
  wire [src_tags_p-1:0] insert_src_tags_v;

  for (i = 0; i < src_tags_p; i++)
    begin : ins
      for (j = 0; j < wakeup_tags_p; j++)
        begin : wake
          assign insert_bypass[i][j] = insert_src_tags_v_i[i] & wakeup_tags_v_i[j]
                                       & (insert_src_tags_i[i] == wakeup_tags_i[j]);
        end

      assign insert_src_tags_v[i] = insert_src_tags_v_i[i] & ~(|insert_bypass[i]);
    end
  
  for (i = 0; i < els_p; i++)
    begin  : entry
      bsg_scheduler_dataflow_entry #(.tag_width_p   (tag_width_p)
                                    ,.src_tags_p    (src_tags_p )
                                    ,.wakeup_tags_p (wakeup_tags_p )
                                    ) entry
      (.clk_i        (clk_i)
       ,.reset_i     (reset_i)
       
       // we write if there is space, and we have incoming data
       ,.we_i        (insert_allocated_id_one_hot_o[i] & insert_v_i)

       ,.src_tags_v_i   (insert_src_tags_v     )
       ,.src_tags_i     (insert_src_tags_i     )
       ,.src_bypass_i   (insert_bypass         )
       ,.wakeup_tags_v_i(wakeup_tags_v_i)
       ,.wakeup_tags_i  (wakeup_tags_i  )
       ,.busy_o        (busies_lo[i])
       
       // bypass logic
       ,.bypass_o    (selected_bypass_lo [i])
       ,.src_tags_o  (src_tags_lo [i])
      );
    end   
  
  // select among available entries for dispatch

  wire [els_p-1:0] ready_to_issue = ~busies_lo & active_r_lo;
  
  
  bsg_priority_encode_one_hot_out #(
    .width_p(els_p)
    ,.lo_to_hi_p(1)
  ) pe0 (
    .i   (ready_to_issue)

  // this one hot signal can be used for a one hot mux to pull out the instruction
  // info, e.g. dest register or delay. it can also be used to free the entry 
  // from the scheduler
    
    ,.o  (selected_operation_one_hot_o)
    ,.v_o(selected_operation_v_o)
  );

  wire alloc_id_v_lo;
  
  // instruction bit vector
  bsg_id_pool_dealloc_alloc_one_hot #(.els_p(els_p)) idpool
  (.clk_i              (clk_i)
   ,.reset_i           (reset_i)
   ,.active_ids_r_o    (active_r_lo)
   ,.alloc_id_one_hot_o(insert_allocated_id_one_hot_o)
   ,.alloc_id_v_o      (alloc_id_v_lo)
   
   // an input for the leaf module; and an output for this module
   ,.alloc_yumi_i      (insert_src_yumi_o)
   
   // deallocate spot for instruction that has been selected
   ,.dealloc_ids_i     (selected_operation_one_hot_o)

  );
  
  // successfully enqueud
  assign insert_src_yumi_o = alloc_id_v_lo & insert_v_i;
  
  // pull out bypass data for the selected item
  bsg_mux_one_hot # (.width_p(src_tags_p*wakeup_tags_p)
                     ,.els_p(els_p)) bmoh
  (.data_i        (selected_bypass_lo)
   ,.sel_one_hot_i(selected_operation_one_hot_o)
   ,.data_o       (selected_bypass_o)
  );

  // and its source tags
  bsg_mux_one_hot # (.width_p(src_tags_p*tag_width_p)
                     ,.els_p(els_p)) tmoh
  (.data_i        (src_tags_lo)
   ,.sel_one_hot_i(selected_operation_one_hot_o)
   ,.data_o       (selected_src_tags_o)
  );

`ifndef BSG_HIDE_FROM_SYNTHESIS
  // a tag may be on only one wakeup port in a cycle
  for (i = 0; i < wakeup_tags_p; i++)
    begin : wk1
      for (j = i+1; j < wakeup_tags_p; j++)
        begin : wk2
          always_ff @(negedge clk_i)
            assert (reset_i !== 1'b0
                    || ~(wakeup_tags_v_i[i] & wakeup_tags_v_i[j] & (wakeup_tags_i[i] == wakeup_tags_i[j])))
              else $error("%m: the same tag is on wakeup ports %0d and %0d", i, j);
        end
    end
`endif
  
  
endmodule

`BSG_ABSTRACT_MODULE(bsg_scheduler_dataflow)
