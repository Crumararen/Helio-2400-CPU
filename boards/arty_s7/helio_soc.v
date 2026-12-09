// Minimal Helio 2400 SoC: 16 KiB BRAM + memory-mapped UART TX + LEDs.
// Memory map (byte addresses, big-endian words, byte lane = addr[0]):
//   0x000000-0x003FFF  RAM (code at 0; stack region 0x003800-0x003FFF)
//   0x800000  UART_DATA   (write: low byte of word, or the byte lane of a byte store, is sent)
//   0x800002  UART_STATUS (read: bit0 = TX busy)
//   0x800004  LEDS        (read/write: bits 3:0)
module helio_soc #(parameter HEXFILE = "prog.hex", parameter CLKDIV = 104) (
	input  clk, rst,            // rst active high, synchronous to clk
	output uart_tx,
	output reg [3:0] leds
);
	wire [23:0] addr; wire [15:0] cpu_dout; wire req, wr, word;
	reg  memready = 1'b1;
	reg  [15:0] rdata = 16'h0000;

	helio2400 cpu (.clock(clk), .reset(rst), .interrupt(1'b0), .memready(memready),
		.data_in(rdata), .stackconfig(3'b100),   // 1024 cells, byte-addressed (stride 2) = 2 KiB
		.stackoffset(24'h003800), .addr_out(addr), .data_out(cpu_dout),
		.mem_req(req), .mem_write(wr), .writeword(word));

	// ---- BRAM ----
	reg [15:0] ram [0:8191];
	initial $readmemh(HEXFILE, ram);
	reg  [12:0] raddr; reg [1:0] rwe; reg [15:0] rwd; reg [15:0] ramq;
	always @(posedge clk) begin
		if (rwe[1]) ram[raddr][15:8] <= rwd[15:8];
		if (rwe[0]) ram[raddr][7:0]  <= rwd[7:0];
		ramq <= ram[raddr];
	end

	// ---- UART TX ----
	reg [9:0] shreg = 10'h3FF; reg [3:0] nbit = 0; reg [7:0] baud = 0; reg busy = 0;
	assign uart_tx = shreg[0];
	reg tx_go; reg [7:0] tx_byte;
	always @(posedge clk) begin
		if (rst) begin shreg <= 10'h3FF; busy <= 0; nbit <= 0; baud <= 0; end
		else if (!busy) begin
			if (tx_go) begin shreg <= {1'b1, tx_byte, 1'b0}; busy <= 1; nbit <= 0; baud <= 0; end
		end else if (baud == CLKDIV-1) begin
			baud <= 0; shreg <= {1'b1, shreg[9:1]};
			if (nbit == 9) busy <= 0; else nbit <= nbit + 1;
		end else baud <= baud + 1;
	end

	// ---- memory controller (README section 6.1 handshake) ----
	localparam IDLE = 0, ACC = 1, FIN = 2;
	reg [1:0] st = IDLE;
	reg [23:0] a; reg [15:0] d; reg w, ww;
	wire is_io = a[23];
	always @(posedge clk) begin
		tx_go <= 0; rwe <= 2'b00;
		if (rst) begin st <= IDLE; memready <= 1'b1; leds <= 4'h0; end
		else case (st)
			IDLE: if (req) begin
				a <= addr; d <= cpu_dout; w <= wr; ww <= word;
				memready <= 1'b0;                 // acknowledge: low
				raddr <= addr[13:1];
				if (!addr[23] && wr) begin
					rwd <= cpu_dout;
					rwe <= word ? 2'b11 : (addr[0] ? 2'b01 : 2'b10);
					if (!word && addr[0]) rwd <= {8'h00, cpu_dout[15:8]};
				end
				st <= ACC;
			end
			ACC: begin   // BRAM read data (or I/O result) available next cycle
				st <= FIN;
			end
			FIN: begin
				if (is_io) begin
					case (a[3:1])
						3'd0: begin rdata <= 16'h0000; if (w && !busy) begin tx_go <= 1; tx_byte <= ww ? d[7:0] : d[15:8]; end end
						3'd1: rdata <= {15'h0000, busy};
						3'd2: begin rdata <= {12'h000, leds}; if (w) leds <= ww ? d[3:0] : d[11:8]; end
						default: rdata <= 16'h0000;
					endcase
				end else if (ww) rdata <= ramq;
				else rdata <= a[0] ? {ramq[7:0], 8'h00} : {ramq[15:8], 8'h00};  // byte in HIGH lane
				memready <= 1'b1;
				st <= IDLE;
			end
		endcase
	end
endmodule
