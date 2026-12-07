// Arty S7-25 top: 12 MHz clock directly, BTN0 = reset.
module arty_s7_top (
	input  CLK12, BTN0,
	output UART_TX,          // FPGA -> FTDI (T15)
	input  UART_RX,          // unused (R15)
	output [3:0] LED
);
	reg [2:0] sync = 3'b000; reg [15:0] cnt = 0; reg btn_db = 0;
	reg [11:0] por = 12'd0;   // hold reset ~340 us after configuration
	always @(posedge CLK12) begin
		sync <= {sync[1:0], BTN0};
		if (sync[2] != btn_db) begin cnt <= cnt + 1; if (&cnt) begin btn_db <= sync[2]; cnt <= 0; end end
		else cnt <= 0;
		if (!(&por)) por <= por + 1;
	end
	wire rst = btn_db | ~(&por);
	helio_soc #(.HEXFILE("prog.hex")) soc (.clk(CLK12), .rst(rst), .uart_tx(UART_TX), .leds(LED));
endmodule
