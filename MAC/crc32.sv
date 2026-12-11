/*

* Computes the Ethernet CRC-32 one byte per clock when data_valid is high.
* Reset and init seed the checksum with 0xFFFFFFFF.
* The module holds its state between valid bytes and outputs the bitwise complement of the running checksum.

*/
module crc32 
(

    input logic clk,
    input logic rst_n,
    input logic init,
    input logic data_valid,
    input logic [7:0] data,
    output logic [31:0] crc

);


logic [31:0] internal_register;
assign crc = ~internal_register;


always_ff @(posedge clk)
begin

	if (!rst_n || init)
	begin
		internal_register <= 32'hFFFFFFFF;
	end
	else if (data_valid)
	begin

		logic [31:0] internal_step;
		logic temp_bit;
		localparam logic [31:0] polynomial_constant = 32'hEDB88320;

		internal_step = internal_register ^ {24'h000000, data};

		for (int i = 0; i < 8; i++)
		begin
			
			temp_bit = internal_step[0];
			internal_step = (internal_step >> 1'b1);

			if (temp_bit == 1'b1)
			begin
				internal_step = (internal_step ^ polynomial_constant);
			end

		end	

		internal_register <= internal_step;

	end

end

endmodule
