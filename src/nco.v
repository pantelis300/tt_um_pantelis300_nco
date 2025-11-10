// --------------------------------------------------------------------------
// Numerically Controlled Oscillator (NCO) with linear-interpolated sine
// output.
// --------------------------------------------------------------------------
// - 8-bit freq_ctrl controls the output frequency
// - 8-bit dac_out drives a DAC
// - Uses 16-bit phase accumulator + sine ROM + linear interpolation
//   between samples.
//
// Frequency relationship (with PHASE_WIDTH = 16, ROM_ADDR_BITS = 6)
// 	f_out = (freq_ctrl / 2^PHASE_WIDTH) * f_clk
// --------------------------------------------------------------------------

module nco
(
  input  wire			  clk,
  input  wire			  reset_n,
  input	 wire			  enable,
  input	 wire [7:0]	freq_ctrl,
  output wire [7:0] dac_out
);

  localparam PHASE_WIDTH		= 16;
  localparam INTEGER_WIDTH	= 8;
  localparam FRACTION_WIDTH	= PHASE_WIDTH - INTEGER_WIDTH;
  localparam AMPLITUDE_WIDTTH	= 8;

  reg 	[PHASE_WIDTH-1:0] phase_accum_reg;
  wire 	[PHASE_WIDTH-1:0] phase_incr;

  assign phase_incr = {8'h00, freq_ctrl};

  always @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
      phase_accum_reg <= {PHASE_WIDTH{1'b0}};
    end
    else if (enable) begin
      phase_accum_reg <= phase_accum_reg + phase_incr;
    end
  end

  // Integer index & Fractional part
  wire [INTEGER_WIDTH-1:0] idx0, idx1;
  wire [FRACTION_WIDTH-1:0] fraction;

  assign idx0 = phase_accum_reg[PHASE_WIDTH-1 -: INTEGER_WIDTH];
  assign idx1 = idx0 + 8'h01;
  assign fraction = phase_accum_reg[FRACTION_WIDTH-1:0];

  // ------------------------------------------------------------------
  // Quarter-wave mapping
  // 	- quad[1:0] = idx[7:6]
  // 	- idx inside the quad = idx[5:0]
  // Use quarter ROM addresses qaddr0/qaddr1 and sign flags sgn0/sgn1.
  // ------------------------------------------------------------------
  localparam ROM_ADDR_BITS	= 6;	// 64-entry quarter ROM
  wire [ROM_ADDR_BITS-1:0] idx_in_quad0, idx_in_quad1;

  assign idx_in_quad0 	= idx0[ROM_ADDR_BITS-1:0];
  assign idx_in_quad1 	= idx1[ROM_ADDR_BITS-1:0];

  wire [1:0] quad0, quad1;
  assign quad0  = idx0[7:6];
  assign quad1 	= idx1[7:6];

  wire [ROM_ADDR_BITS-1:0] qaddr0, qaddr1;
  assign qaddr0 = (quad0 == 2'b01 || quad0 == 2'b11) ? (6'd63 - idx_in_quad0) : idx_in_quad0;
  assign qaddr1 = (quad1 == 2'b01 || quad1 == 2'b11) ? (6'd63 - idx_in_quad1) : idx_in_quad1;

  wire sign0, sign1;
  assign sign0 = (quad0 == 2'b10) || (quad0 == 2'b11);
  assign sign1 = (quad1 == 2'b10) || (quad1 == 2'b11);

  wire [AMPLITUDE_WIDTTH-1:0] quarter_wave_sine_data_0, quarter_wave_sine_data_1;

  sine_quarter_wave_rom Isine_quarter_wave_rom
  (
    .addr0	(qaddr0),
    .addr1	(qaddr1),
    .data0	(quarter_wave_sine_data_0),
    .data1	(quarter_wave_sine_data_1)
  );

  wire [AMPLITUDE_WIDTTH-1:0] sine_sample_0, sine_sample_1;

  assign sine_sample_0 = sign0 ? (8'd128 - quarter_wave_sine_data_0) : (8'd128 + quarter_wave_sine_data_0);
  assign sine_sample_1 = sign1 ? (8'd128 - quarter_wave_sine_data_1) : (8'd128 + quarter_wave_sine_data_1);

  // -----------------------------------------------------------------------------------------------------
  // Linear Interpolation
  // -----------------------------------------------------------------------------------------------------
  wire signed [AMPLITUDE_WIDTTH:0] 			            diff;
  wire signed [AMPLITUDE_WIDTTH+FRACTION_WIDTH:0] 	mult;
  wire signed [AMPLITUDE_WIDTTH:0]			            scaled_diff;
  wire signed [AMPLITUDE_WIDTTH:0]			            sine_sample_0__sign_extended;
  wire signed [AMPLITUDE_WIDTTH:0]			            sum;
  wire 	      [AMPLITUDE_WIDTTH-1:0]			          interpolated_sine_sample;

  assign diff         = $signed({1'b0, sine_sample_1}) - $signed({1'b0, sine_sample_0});
  assign mult         = diff * $signed({1'b0, fraction});
  assign scaled_diff  = mult >> FRACTION_WIDTH;
  assign sine_sample_0__sign_extended = $signed({1'b0, sine_sample_0});
  assign sum                          = sine_sample_0__sign_extended + scaled_diff;
  assign interpolated_sine_sample     = sum[AMPLITUDE_WIDTTH-1:0];

  reg [AMPLITUDE_WIDTTH-1:0] dac_out_reg;
  always @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
      dac_out_reg <= {AMPLITUDE_WIDTTH{1'b0}};
    end
    else if (enable) begin
      dac_out_reg <= interpolated_sine_sample; 
    end
  end
  assign dac_out = dac_out_reg;
endmodule

module sine_quarter_wave_rom
(
  input  wire [5:0] addr0,
  input  wire [5:0] addr1,
  output reg  [7:0] data0,
  output reg  [7:0] data1
);

  // Port 0
  always @* begin
    case (addr0)
      6'd0:  data0 = 8'd0;
      6'd1:  data0 = 8'd3;
      6'd2:  data0 = 8'd6;
      6'd3:  data0 = 8'd9;
      6'd4:  data0 = 8'd12;
      6'd5:  data0 = 8'd16;
      6'd6:  data0 = 8'd19;
      6'd7:  data0 = 8'd22;
      6'd8:  data0 = 8'd25;
      6'd9:  data0 = 8'd28;
      6'd10: data0 = 8'd31;
      6'd11: data0 = 8'd34;
      6'd12: data0 = 8'd37;
      6'd13: data0 = 8'd40;
      6'd14: data0 = 8'd43;
      6'd15: data0 = 8'd46;
      6'd16: data0 = 8'd49;
      6'd17: data0 = 8'd51;
      6'd18: data0 = 8'd54;
      6'd19: data0 = 8'd57;
      6'd20: data0 = 8'd60;
      6'd21: data0 = 8'd63;
      6'd22: data0 = 8'd65;
      6'd23: data0 = 8'd68;
      6'd24: data0 = 8'd71;
      6'd25: data0 = 8'd73;
      6'd26: data0 = 8'd76;
      6'd27: data0 = 8'd78;
      6'd28: data0 = 8'd81;
      6'd29: data0 = 8'd83;
      6'd30: data0 = 8'd85;
      6'd31: data0 = 8'd88;
      6'd32: data0 = 8'd90;
      6'd33: data0 = 8'd92;
      6'd34: data0 = 8'd94;
      6'd35: data0 = 8'd96;
      6'd36: data0 = 8'd98;
      6'd37: data0 = 8'd100;
      6'd38: data0 = 8'd102;
      6'd39: data0 = 8'd104;
      6'd40: data0 = 8'd106;
      6'd41: data0 = 8'd107;
      6'd42: data0 = 8'd109;
      6'd43: data0 = 8'd111;
      6'd44: data0 = 8'd112;
      6'd45: data0 = 8'd113;
      6'd46: data0 = 8'd115;
      6'd47: data0 = 8'd116;
      6'd48: data0 = 8'd117;
      6'd49: data0 = 8'd118;
      6'd50: data0 = 8'd120;
      6'd51: data0 = 8'd121;
      6'd52: data0 = 8'd122;
      6'd53: data0 = 8'd122;
      6'd54: data0 = 8'd123;
      6'd55: data0 = 8'd124;
      6'd56: data0 = 8'd125;
      6'd57: data0 = 8'd125;
      6'd58: data0 = 8'd126;
      6'd59: data0 = 8'd126;
      6'd60: data0 = 8'd126;
      6'd61: data0 = 8'd127;
      6'd62: data0 = 8'd127;
      6'd63: data0 = 8'd127;
      default: data0 = 8'd0;
    endcase
  end

  // Port 1
  always @* begin
    case (addr1)
      6'd0:  data1 = 8'd0;
      6'd1:  data1 = 8'd3;
      6'd2:  data1 = 8'd6;
      6'd3:  data1 = 8'd9;
      6'd4:  data1 = 8'd12;
      6'd5:  data1 = 8'd16;
      6'd6:  data1 = 8'd19;
      6'd7:  data1 = 8'd22;
      6'd8:  data1 = 8'd25;
      6'd9:  data1 = 8'd28;
      6'd10: data1 = 8'd31;
      6'd11: data1 = 8'd34;
      6'd12: data1 = 8'd37;
      6'd13: data1 = 8'd40;
      6'd14: data1 = 8'd43;
      6'd15: data1 = 8'd46;
      6'd16: data1 = 8'd49;
      6'd17: data1 = 8'd51;
      6'd18: data1 = 8'd54;
      6'd19: data1 = 8'd57;
      6'd20: data1 = 8'd60;
      6'd21: data1 = 8'd63;
      6'd22: data1 = 8'd65;
      6'd23: data1 = 8'd68;
      6'd24: data1 = 8'd71;
      6'd25: data1 = 8'd73;
      6'd26: data1 = 8'd76;
      6'd27: data1 = 8'd78;
      6'd28: data1 = 8'd81;
      6'd29: data1 = 8'd83;
      6'd30: data1 = 8'd85;
      6'd31: data1 = 8'd88;
      6'd32: data1 = 8'd90;
      6'd33: data1 = 8'd92;
      6'd34: data1 = 8'd94;
      6'd35: data1 = 8'd96;
      6'd36: data1 = 8'd98;
      6'd37: data1 = 8'd100;
      6'd38: data1 = 8'd102;
      6'd39: data1 = 8'd104;
      6'd40: data1 = 8'd106;
      6'd41: data1 = 8'd107;
      6'd42: data1 = 8'd109;
      6'd43: data1 = 8'd111;
      6'd44: data1 = 8'd112;
      6'd45: data1 = 8'd113;
      6'd46: data1 = 8'd115;
      6'd47: data1 = 8'd116;
      6'd48: data1 = 8'd117;
      6'd49: data1 = 8'd118;
      6'd50: data1 = 8'd120;
      6'd51: data1 = 8'd121;
      6'd52: data1 = 8'd122;
      6'd53: data1 = 8'd122;
      6'd54: data1 = 8'd123;
      6'd55: data1 = 8'd124;
      6'd56: data1 = 8'd125;
      6'd57: data1 = 8'd125;
      6'd58: data1 = 8'd126;
      6'd59: data1 = 8'd126;
      6'd60: data1 = 8'd126;
      6'd61: data1 = 8'd127;
      6'd62: data1 = 8'd127;
      6'd63: data1 = 8'd127;
      default: data1 = 8'd0;
    endcase
  end
endmodule
