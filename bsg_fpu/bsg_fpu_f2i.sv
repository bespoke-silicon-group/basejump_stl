/**
 *  bsg_fpu_f2i.sv
 *
 *  @author Tommy Jung
 *
 *  Parameterized float-to-int converter.
 *  It supports conversion to signed or unsigned int.
 *
 *  Casting float to int should drop the fractional part, instead of 
 *  rounding up.
 *
 *  The invalid flag is raised if the input float is NaN or infinite, or if
 *  the value left after dropping the fractional part does not fit the target
 *  int. A negative float above -1 leaves zero, which fits unsigned int too.
 *
 *  With invalid, the output is the int nearest the input: the largest int if
 *  the input is too big, +infinity or NaN, and the smallest int (zero for
 *  unsigned) if it is too negative or -infinity. RISC-V FCVT gives the same.
 *
 */

`include "bsg_defines.sv"

`include "bsg_fpu_defines.svh"

module bsg_fpu_f2i
  #(parameter `BSG_INV_PARAM(e_p)
    , parameter `BSG_INV_PARAM(m_p)

    , localparam width_lp=(e_p+m_p+1)
    , localparam bias_lp={1'b0, {(e_p-1){1'b1}}}
  )
  (
    input [width_lp-1:0] a_i // input float
    , input signed_i

    , output logic [width_lp-1:0] z_o // output int
    , output logic invalid_o
  );


  // preprocess
  //
  logic sign;
  logic [e_p-1:0] exp;
  logic [m_p-1:0] mantissa;
  logic zero;
  logic nan;
  logic infty;
  
  bsg_fpu_preprocess #(
    .e_p(e_p)
    ,.m_p(m_p)
  ) preprocess (
    .a_i(a_i)
    ,.zero_o(zero)
    ,.nan_o(nan)
    ,.sig_nan_o()
    ,.infty_o(infty)
    ,.exp_zero_o()
    ,.man_zero_o()
    ,.denormal_o()
    ,.sign_o(sign)
    ,.exp_o(exp)
    ,.man_o(mantissa)
  );

  // determine if exp is in range
  //
  logic exp_too_big;
  logic exp_too_small;

  assign exp_too_big = signed_i
    ? (exp > (bias_lp+width_lp-2))
    : (exp > (bias_lp+width_lp-1));
    //? (exp > 8'd157)
    //: (exp > 8'd158);
  assign exp_too_small = exp < bias_lp; 

  // the most negative signed int, -2^(width_lp-1), is the one value with its
  // exponent that still fits.
  logic signed_min;
  assign signed_min = signed_i & sign
    & (exp == (bias_lp+width_lp-1)) & (mantissa == '0);

  // determine shift amount
  //
  // For an exponent in range, the shift is at most width_lp-1. That needs
  // more than e_p bits when the exponent is narrow (e.g. e_p=3), so shamt
  // is sized for the width rather than for the exponent.
  localparam shamt_width_lp = `BSG_SAFE_CLOG2(width_lp)+1;

  logic [width_lp-1:0] preshift;
  logic [shamt_width_lp-1:0] shamt;
  logic [width_lp-1:0] shifted;

  assign preshift = signed_i
    ? {1'b0, 1'b1, mantissa, {(width_lp-2-m_p){1'b0}}}
    : {1'b1, mantissa, {(width_lp-1-m_p){1'b0}}};

  assign shamt = signed_i
    ? (shamt_width_lp)'((bias_lp+width_lp-2) - exp)
    : (shamt_width_lp)'((bias_lp+width_lp-1) - exp);

  assign shifted = preshift >> shamt;


  // invert
  //
  logic [width_lp-1:0] inverted;
  logic [width_lp-1:0] post_round;

  assign inverted = {width_lp{signed_i & sign}} ^ {shifted};
  assign post_round = inverted + (sign);

  always_comb begin

    if (nan) begin
      z_o = signed_i
        ? {1'b0, {(width_lp-1){1'b1}}}
        : {(width_lp){1'b1}};
      invalid_o = 1'b1;
    end
    else if (infty) begin
      //  neg_infty 
      //    signed   = 32'b80000000
      //    unsigned = 32'b00000000
      //  pos_infty
      //    signed   = 32'b7fffffff
      //    unsigned = 32'bffffffff
      z_o = sign
        ? {signed_i, {(width_lp-1){1'b0}}}
        : {~signed_i, {(width_lp-1){1'b1}}};
      invalid_o = 1'b1;
    end
    else if (zero | exp_too_small) begin
      // magnitude below one: dropping the fractional part leaves zero, which
      // fits unsigned int even when the input is negative.
      z_o = '0;
      invalid_o = 1'b0;
    end
    else if (~signed_i & sign) begin
      // negative, with a magnitude of one or more, to unsigned int
      z_o = '0;
      invalid_o = 1'b1;
    end
    else if (signed_min) begin
      z_o = {1'b1, {(width_lp-1){1'b0}}};
      invalid_o = 1'b0;
    end
    else if (exp_too_big) begin
      // the largest or smallest int of the target. A negative input to
      // unsigned int was taken above, so unsigned is too big here.
      z_o = signed_i
        ? (sign
          ? {1'b1, {(width_lp-1){1'b0}}}
          : {1'b0, {(width_lp-1){1'b1}}})
        : {(width_lp){1'b1}};
      invalid_o = 1'b1;
    end
    else begin
      z_o = post_round;
      invalid_o = 1'b0;
    end
  end

endmodule

`BSG_ABSTRACT_MODULE(bsg_fpu_f2i)
