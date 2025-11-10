`timescale 1ns/1ps

module nco_tb;
  logic			  clk;
  logic			  reset_n;
  logic			  enable;
  logic [7:0]	freq_ctrl;
  logic [7:0] dac_out;

  initial begin
    clk = 1'b0;
  end

  always #5 clk = !clk;

  nco Inco
  (
    .clk        (clk),
    .reset_n    (reset_n),
    .enable     (enable),
    .freq_ctrl  (freq_ctrl),
    .dac_out    (dac_out)
  );

  task idle_cycles(int n = 1);
    repeat(n)
      @(posedge clk);
  endtask

  task initialize();
    reset_n = 1'b0;
    enable    = 1'b0;
    freq_ctrl = 8'd90;
    idle_cycles(4);
    reset_n = 1'b1;
    idle_cycles(4);
    enable    = 1'b1;
    idle_cycles(2);
  endtask
  
  task run_freq_n_samples(bit [7:0] freq, int num_samples);
    freq_ctrl = freq;
    for (int i = 0; i < num_samples; ++i) begin
      idle_cycles(1);
      // Capture Samples
      $fwrite(fd, "%0d %0d\n", i, dac_out);
    end
  endtask

  integer fd;
  initial begin
    $dumpfile("waveform.vcd");
    $dumpvars(0, nco_tb);

    fd = $fopen("nco_tb_output_samples.txt", "w");
    if (fd == 0) begin
      $display("[ERROR]: could not open output samples file.");
      $finish;
    end
    $display("Simulation Starts");
    initialize();

    run_freq_n_samples(1,   4096 * 4);
    run_freq_n_samples(32,  2048 * 4);
    run_freq_n_samples(64,  1024 * 4);
    run_freq_n_samples(128,  512 * 4);
    run_freq_n_samples(192,  256 * 4);
    run_freq_n_samples(255,  128 * 4);

    $fclose(fd);
    $finish;
  end
endmodule
