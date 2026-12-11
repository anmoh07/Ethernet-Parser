/*

* Enforces a 12 cycle gap between ethernet frames.
* When frame_done is pulsed it starts the counter and makes gap_done low
* When the 12 cycle counter is finished it makes gap_done high again

*/
module interframe_gap 
(

    input  logic clk,
    input  logic rst_n,
    input  logic frame_done,
    output logic gap_done

);

logic counter_active;
logic [3:0] counter;

always_ff @(posedge clk)
begin

	if (!rst_n)
	begin

		gap_done <= 1'b1;
		counter <= 4'b0000;
		counter_active <= 1'b0;

	end
	else if (frame_done)
	begin

		counter_active <= 1'b1;
		counter <= 4'b0000;
		gap_done <= 1'b0;

	end
	else if (counter_active)
	begin

		if (counter == 4'b1011)
		begin
			counter <= 4'b0000;
			gap_done <= 1'b1;
			counter_active <= 1'b0;
		end
		else
		begin
			counter <= counter + 4'b0001;	
		end

	end

end

endmodule