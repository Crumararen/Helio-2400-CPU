`timescale 1ns/1ps
module tb;
	reg clk = 0, rst = 1; wire tx; wire [3:0] leds;
	always #41.667 clk = ~clk;
	helio_soc #(.HEXFILE("prog.hex")) dut (.clk(clk), .rst(rst), .uart_tx(tx), .leds(leds));
	initial begin #1000 rst = 0; end
	// UART decoder 115200 8N1
	integer i; reg [7:0] b; integer nchar = 0;
	initial begin
		forever begin
			@(negedge tx);
			#(8680.0*1.5);
			for (i = 0; i < 8; i = i + 1) begin b[i] = tx; #8680.0; end
			$write("%c", b); nchar = nchar + 1;
			if (b == "\n") $fflush();
		end
	end
	integer lines = 0; reg [3:0] lastled = 0; integer ledchg = 0;
	always @(leds) begin ledchg = ledchg + 1; $display("[%0t ns] LEDS=%b", $time/1000, leds); end
	initial begin
		#60_000_000;   // 400 ms
		$display("\nTIMEOUT end; chars=%0d ledchanges=%0d", nchar, ledchg); $finish;
	end
endmodule
