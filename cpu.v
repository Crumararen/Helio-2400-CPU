// The CPU ends at the memory pins. The board supplies the stack switches,
// the address decoder, and the memory that answers these requests.
module helio2400 (
	input clock, reset, interrupt, memready,
	input  [15:0] data_in,
	input  [ 2:0] stackconfig,
	input  [23:0] stackoffset,
	output [23:0] addr_out,
	output [15:0] data_out,
	output mem_req, mem_write, writeword
);
	wire [31:0] bus_a, bus_b, bus_c, read_datac;
	wire [31:0] alu_result, product, quotient, remainder, random_value, lsu_data;
	wire [23:0] pc, immediate, request_addr;
	wire [ 3:0] ra, rb, rc, waddr, lsu_waddr, second_dest, sel, alu_op, lsu_op;
	wire [ 6:0] rnd_length;
	wire reg_write, lsu_regwrite, lsu_start, lsu_done, stack_ok;
	wire multiply, divide, mul_done, div_done, rnd_enable, alu_zero;

	// A and B come straight from the register file. Read port C enters
	// the mux at select zero; the mux output is the one shared bus C.
	register_file registers (
		.clock(clock), .reset(reset), .write_enable(reg_write),
		.read_addra(ra), .read_addrb(rb), .read_addrc(rc),
		.write_addr(waddr), .write_data(bus_c),
		.read_dataa(bus_a), .read_datab(bus_b), .read_datac(read_datac)
	);
	mux sources (
		.REG(read_datac), .BUS(bus_a), .ALU(alu_result), .LSU(lsu_data),
		.MUL(product), .DIV(quotient), .MOD(remainder), .RNG(random_value),
		.CLU({8'd0, immediate}), .PC({8'd0, pc}), .sel(sel), .out(bus_c)
	);

	helio_alu arithmetic (.a(bus_a), .b(bus_b), .op(alu_op), .result(alu_result), .zero(alu_zero));
	multiplier mul (.clock(clock), .reset(reset), .start(multiply), .multand(bus_a),
		.multipl(bus_b), .result(product), .done(mul_done));
	divider div_unit (.clock(clock), .reset(reset), .start(divide), .dividend(bus_a),
		.divisor(bus_b), .quotient(quotient), .remainder(remainder), .done(div_done));
	rngen rng (.clock(clock), .reset(reset), .out_enable(rnd_enable),
		.output_length(rnd_length), .randnum(random_value));

	// CALL selects PC on C at launch. Ordinary store data and the palette
	// byte for WCHR are on A. The LSU latches its inputs at acceptance.
	lsu memory_unit (
		.clock(clock), .reset(reset), .memready(memready), .lsu_start(lsu_start),
		.memaddr_in(request_addr), .outdata_in(data_in),
		.intdata_in(lsu_op == 4'd7 ? bus_c : bus_a), .auxdata_in(bus_b[7:0]),
		.regaddr_in(waddr), .second_dest(second_dest), .lsu_op(lsu_op),
		.stackconfig(stackconfig), .stackoffset(stackoffset), .stack_ok(stack_ok),
		.memaddr_out(addr_out), .intdata_out(lsu_data), .outdata_out(data_out),
		.regaddr_out(lsu_waddr), .regwrite(lsu_regwrite), .writeword(writeword),
		.mem_write(mem_write), .mem_req(mem_req), .lsu_done(lsu_done)
	);
	clu control (
		.clock(clock), .reset(reset), .interrupt(interrupt), .lsu_done(lsu_done),
		.lsu_regwrite(lsu_regwrite), .lsu_waddr(lsu_waddr), .stack_ok(stack_ok),
		.mul_done(mul_done), .div_done(div_done), .alu_zero(alu_zero),
		.memdata_in(lsu_data[15:0]), .bus_a(bus_a), .bus_b(bus_b), .bus_c(bus_c),
		.memaddr_out(request_addr), .pc_out(pc), .imm_out(immediate),
		.lsu_start(lsu_start), .alu_op(alu_op), .lsu_op(lsu_op), .busmuxsel(sel),
		.reg_opera(ra), .reg_operb(rb), .reg_operc(rc), .reg_waddr(waddr),
		.reg_write(reg_write), .multiply(multiply), .divide(divide), .modulo(),
		.rnd_enable(rnd_enable), .rnd_length(rnd_length), .second_dest(second_dest)
	);
endmodule
