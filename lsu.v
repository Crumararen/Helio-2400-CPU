
// Man, this thing is a mess. I think it will work now, but like,
// Update: hahahahahhaha. No. Stale data. I fixed it now I think...
module lsu	                       (   // do not trust me on that.
	input             clock,           // Clock signal
	input             reset,           // Reset signal
	input             memready,        // Tied direct to the memready pin, goes high when memory controller is ready
	input             lsu_start,       // The CLU raises this to tell us to do something
	input      [23:0] memaddr_in,      // Memory address in, for any operation that uses external memory
	input      [15:0] outdata_in,      // Data in from the external data bus
	input      [31:0] intdata_in,      // Data in from the internal data bus; also used for second regaddr in rchr
	input      [ 7:0] auxdata_in,      // Bottom 8 bits from data bus 2 so we can fetch two separate bytes at once for WCHR.
	input      [ 3:0] second_dest,     // RCHR character destination from the instruction
	output reg        stack_ok,        // Both halves fit; held until the next request
	input      [ 3:0] regaddr_in,      // Register address in, for pop, load
	input      [ 3:0] lsu_op,          // Load-store unit operation code; push, pop, call, ret, load, store
	input      [ 2:0] stackconfig,     // Stack configuration
	input      [23:0] stackoffset,     // First memory address in the STACK
	output reg [23:0] memaddr_out,     // Memory address out, for push, pop, call, ret, load, store
	output reg [31:0] intdata_out,     // Internal databus, for transferring data between registers
	output reg [15:0] outdata_out,     // External databus, for push, call, store operations
	output reg [ 3:0] regaddr_out,     // Register address out for regwrite, pop, load instructions
	output reg        regwrite,        // Raise high to tell the register file to write to address 
	output reg        writeword,       // Goes direct to the FULLWORD pin on the CPU, for the memory controller's reference
	output reg        mem_write,       // Tell the memory controller to write
	output reg        mem_req,         // Ask the memory controller to do something
	output reg        lsu_done     );  // The CLU should not advance the PC on a clock signal if this is raised high

	localparam LSU_NOP   = 4'd0;   // Don't touch anything!! Gonna get yerself killed. Jaeaysus
        localparam LSU_LOAD  = 4'd1;   // Read  a single 8-bit byte at memory address in memaddr_in
        localparam LSU_STORE = 4'd2;   // Write a single 8-bit byte at memory address in memaddr_in
	localparam LSU_LOAD2 = 4'd3;   // Read  a full 16-bit-word at memory address in memaddr_in
	localparam LSU_STOR2 = 4'd4;   // Write a full 16-bit-word at memory address in memaddr_in
        localparam LSU_PUSH  = 4'd5;   // Push value of intdata_in to stack
        localparam LSU_POP   = 4'd6;   // Pop from stack into specified register in regaddr_in
        localparam LSU_CALL  = 4'd7;   // Push program counter to stack in two passes
        localparam LSU_RET   = 4'd8;   // Pop from stack twice, reconstruct the program pointer
	localparam LSU_WCHR  = 4'd9;   // Write low sixteen bits of intdata_in to memaddr
	localparam LSU_RCHR  = 4'd10;  // Read sixteen bits from address
	localparam LSU_FETCH = 4'd11;  // Fetch CLU Instruction word

	localparam S_IDLE    = 3'd0;   // Waiting for an instruction
	localparam S_MEMWAIT = 3'd1;   // Waiting on memory controller
	localparam S_NEXT    = 3'd2;   // Run second step of multicycle instructions
	localparam S_WB1     = 3'd3;   // Writeback 1
	localparam S_WB2     = 3'd4;   // Writeback 2 
	localparam S_DONE    = 3'd5;   // We're done, signal the CLU and go back to idle

	reg         first_boot = 0;    // defaults to 0 from poweroff, is maintained through resets to protect stack pointer from reset
	reg         half_select;       // if low, first half (high) - if high, second half (low)
	reg         membusyseen;       // Remains low until memready first goes low after a new memory request
	reg  [15:0] first_half;        // Holds the first half of a 32-bit load from memory of any sort
	reg  [15:0] rchr_data;         // Holds the 16-bit-word for the RCHR instruction
	reg  [ 2:0] state;             // Tracks stage of the state machine we're in
	reg  [ 3:0] operlatch;         // Protect operation across state machine
	reg  [23:0] addrlatch;         // Protect address across state machine
	reg  [31:0] datalatch;         // Protect data across state machine
	reg  [ 7:0] auxilatch;         // Protect auxiliary data
	reg  [ 3:0] destlatch;         // Protect destination 1 
	reg  [ 3:0] des2latch;         // Protect destination 2
	reg  [31:0] restlatch;         // Protect result
	reg  [12:0] sp;                // Stack pointer
	reg  [12:0] topstack;          // Top of the stack
        reg  [23:0] returnaddr;        // Return address for RET command 
	// SP points to the next free cell. A pop starts one cell above it.
	wire popping = lsu_op == LSU_POP || lsu_op == LSU_RET;
	wire pushing = lsu_op == LSU_PUSH || lsu_op == LSU_CALL;
	wire stack_fits = popping ? ({1'b0, sp} + 14'd2 <= topstack) : (sp >= 2);
	wire pop_step = state == S_IDLE ? popping : (operlatch == LSU_POP || operlatch == LSU_RET);
	wire [12:0] cell_index = pop_step ? sp + 13'd1 : sp;
	wire [13:0] effectivesp = stackconfig[2] ? {cell_index, 1'b0} : {1'b0, cell_index}; // If the highest bit of stackconfig is high, stack is byte addressed.
	// By shifting the value of the stackpointer left by 1, we double its value, giving us the byte address instead of the word address.
        wire [23:0] stackaddr = stackoffset + effectivesp;

	// This is the state machine.. It tracks all our multicycle instructions so we know what to do on each clock cycle.
	always @(posedge clock) begin // You are correct, this is probably convoluted, but, i mean... fuck it.

		if (!first_boot) begin
			case (stackconfig[1:0])
				2'b00: begin
					sp       <= 13'd1023;   // Sorry, the stupid comments above and below used to be contiguous,
					topstack <= 13'd1023;   // but I had to put this here so that on the first boot, we properly
				end                             // set the stackpointer to the top of the stack. After all, it grows
				2'b01: begin                    // downwards, and doesn't have a fixed size; the size is configured
					sp       <= 13'd2047;   // with a hardware switch. Also due to that, we kinda have to save 
					topstack <= 13'd2047;   // the top of our stack so that we can guard against stack underflow
				end                             // and all that shit.
				2'b10: begin                    // 
					sp       <= 13'd4095;   // Stupid, right?
					topstack <= 13'd4095;   // 
				end                             // Anyways, I think that I have a cold so I'm probably about to do a
				2'b11: begin                    // bunch of weird shit I won't understand later on when my brain is
					sp       <= 13'd8191;   // uncoldified so I'mma write a lot of comments in the hopes that
					topstack <= 13'd8191;   // literally like any of them whatsoever end up being useful to me
				end                             // later on when I have to read this shit and make it work together.
			endcase                                 // Hope I don't hate em all idk i'm tired and head hertz.
			first_boot <= 1;
		end else if (!reset && state == S_MEMWAIT && membusyseen && memready && half_select) begin
			// Commit SP after the entire pair. A warm reset between halves
			// leaves the next free cell at the last committed boundary.
			if (operlatch == LSU_PUSH || operlatch == LSU_CALL) sp <= sp - 13'd2;
			if (operlatch == LSU_POP  || operlatch == LSU_RET)  sp <= sp + 13'd2;
		end
	end

	always @(posedge clock or posedge reset) begin
		if (reset) begin                       // You try to teach yourself how to do this shit in a week man.
			stack_ok    <= 0;
			half_select <= 0;              // Anyways, back to the program. I won't be using too many comments here
			membusyseen <= 0;              // Because this part is pretty simple, and I can't make em pretty here TvT
			first_half  <= 16'h0000;
			state       <= S_IDLE;
			operlatch   <= LSU_NOP;
			addrlatch   <= 24'd0;
			datalatch   <= 32'd0;
			auxilatch   <= 8'd0;
			destlatch   <= 4'd0;
			des2latch   <= 4'd0;
			restlatch   <= 32'd0;
			rchr_data   <= 16'd0;
                        returnaddr  <= 24'd0;

		end else begin

			case (state)

				S_IDLE: begin

					if (lsu_start) begin

						if (lsu_op == LSU_NOP) begin
							operlatch   <= LSU_NOP;
							state       <= S_DONE;
						end else begin
							membusyseen <= 0;
							half_select <= 0;
							operlatch   <= lsu_op;
							datalatch   <= intdata_in;
							auxilatch   <= auxdata_in;
							destlatch   <= regaddr_in;
							des2latch   <= second_dest;
							returnaddr  <= intdata_in[23:0];
							stack_ok    <= stack_fits;
							// Reject a short pair here, before MEMREQ can reach memory.
							state       <= ((popping || pushing) && !stack_fits) ? S_DONE : S_MEMWAIT;
							case (lsu_op)
								LSU_PUSH, LSU_POP, LSU_CALL, LSU_RET: addrlatch <= stackaddr;
								default: addrlatch <= memaddr_in;
							endcase
						end
					end
				end

				S_MEMWAIT: begin

					if (!membusyseen && !memready) begin
						membusyseen <= 1;
					end
					if (membusyseen && memready) begin

						case (operlatch)

							LSU_POP, LSU_RET: begin
								if (!half_select) begin
									first_half <= outdata_in; // Low half was pushed last.
									state <= S_NEXT;
								end else begin
									restlatch <= {outdata_in, first_half};
									state <= operlatch == LSU_POP ? S_WB1 : S_DONE;
								end
							end

							LSU_PUSH, LSU_CALL: state <= half_select ? S_DONE : S_NEXT;

							LSU_LOAD: begin
								restlatch <= {24'h000000, outdata_in[15:8]};
								state     <= S_WB1;
							end

							LSU_LOAD2, LSU_FETCH: begin
								restlatch <= {16'h0000, outdata_in[15:0]};
								state     <= S_WB1;
							end

							LSU_RCHR: begin
								rchr_data <= outdata_in;
								state     <= S_WB1;
							end

							LSU_WCHR, LSU_STORE, LSU_STOR2: begin
								state     <= S_DONE;
							end

							default: begin
								state     <= S_DONE;
							end
						endcase

					end

				end

				S_NEXT: begin

					membusyseen   <= 0;
					half_select   <= 1;
					case (operlatch)
						// Step from the first latched address. SP commits at the end.
						LSU_PUSH, LSU_CALL: addrlatch <= addrlatch - (stackconfig[2] ? 24'd2 : 24'd1);
						LSU_POP, LSU_RET:   addrlatch <= addrlatch + (stackconfig[2] ? 24'd2 : 24'd1);
						default: addrlatch <= memaddr_in;
					endcase
					state         <= S_MEMWAIT;

				end

				S_WB1: begin

					if (operlatch == LSU_RCHR)
						state <= S_WB2;
					else
						state <= S_DONE;
				end

				S_WB2: begin
					state    <= S_DONE;
				end

				S_DONE: begin
					state    <= S_IDLE;
				end

				default: begin
					state    <= S_IDLE;
				end

			endcase

		end
	end

	always @(*) begin

		lsu_done    = (state == S_DONE);
		mem_req     = 0;
		mem_write   = 0;
		memaddr_out = addrlatch;
		outdata_out = 16'h0000;
		writeword   = 0;
		intdata_out = 32'h00000000;
		regaddr_out = destlatch;
		regwrite    = 0;

		if (state == S_MEMWAIT && !membusyseen) begin
			mem_req = 1;

			case (operlatch)
				LSU_STORE, LSU_STOR2, LSU_PUSH, LSU_CALL, LSU_WCHR:
					mem_write = 1;
				default:
					mem_write = 0;
			endcase
		end

		// Alright, let's start on the combinational logic now.
		case (operlatch)
			LSU_LOAD, LSU_STORE:
				writeword = 0;
			default:
				writeword = 1;
		endcase

		case (operlatch)
			LSU_STORE: outdata_out = {datalatch[7:0], 8'h00};
			LSU_STOR2: outdata_out = datalatch[15:0];
			LSU_WCHR:  outdata_out = {datalatch[7:0], auxilatch[7:0]};
			LSU_PUSH:  outdata_out = half_select ? datalatch[15:0] : datalatch[31:16];
			LSU_CALL:  outdata_out = half_select ? returnaddr[15:0] : {8'h00, returnaddr[23:16]};
			default:   outdata_out = 16'h0000;
		endcase

		// I wonder why it is that I seem to go always from either the extreme level
		// of leaving comments on every single line of code I ever write or to the
		// other extreme of seemingly never writing any comments at all?
		// Surely a balance can by struck, no?
		// Hmmmmmm. Well, anyways.
		// Get updated, loser.

		// Register writeback
		case (state)

			S_WB1: begin
				case (operlatch)
					LSU_LOAD, LSU_LOAD2, LSU_POP: begin
						regwrite    = 1;
						regaddr_out = destlatch;
						intdata_out = restlatch;
					end
	
					LSU_RCHR: begin
						regwrite    = 1;
						regaddr_out = destlatch;
						intdata_out = {24'h000000, rchr_data[15:8]};
					end
				endcase
			end

			S_WB2: begin
				if (operlatch == LSU_RCHR) begin
					regwrite    = 1;
					regaddr_out = des2latch;
					intdata_out = {24'h000000, rchr_data[7:0]};
				end
			end

			S_DONE: begin
				if(operlatch == LSU_RET || operlatch == LSU_FETCH)
					intdata_out = restlatch;
			end

		endcase

	end

endmodule
