module simplified_sha256 #(parameter integer NUM_OF_WORDS = 40)(
 input logic  clk, rst_n, start,
 input logic  [15:0] input_addr, hash_addr,
 output logic done, memory_clk, memory_we,
 output logic [15:0] memory_addr,
 output logic [31:0] memory_write_data,
 input logic [31:0] memory_read_data);

// FSM state variables 
enum logic [2:0] {IDLE, READ, BLOCK, COMPUTE, WRITE} state;

// NOTE : Below mentioned frame work is for reference purpose.
// Local variables might not be complete and you might have to add more variables
// or modify these variables. Code below is more as a reference.

// Local variables
logic [31:0] w[64];
  logic [31:0] message[64];
logic [31:0] wt;
logic [31:0] S0,S1; // 
logic [31:0] hash0, hash1, hash2, hash3, hash4, hash5, hash6, hash7;
logic [31:0] A, B, C, D, E, F, G, H;
logic [ 7:0] i, j;
logic [15:0] offset; // in word address
logic [ 7:0] num_blocks;
logic        enable_write;
logic [15:0] present_addr;
logic [31:0] present_write_data;
logic [15:0] temp_write_addr;
logic [512:0] data_read;
logic [ 7:0] tstep;
logic [31:0] lastHash[8];
logic [ 7:0] readHold;

// SHA256 K constants
parameter int k[0:63] = '{
   32'h428a2f98,32'h71374491,32'hb5c0fbcf,32'he9b5dba5,32'h3956c25b,32'h59f111f1,32'h923f82a4,32'hab1c5ed5,
   32'hd807aa98,32'h12835b01,32'h243185be,32'h550c7dc3,32'h72be5d74,32'h80deb1fe,32'h9bdc06a7,32'hc19bf174,
   32'he49b69c1,32'hefbe4786,32'h0fc19dc6,32'h240ca1cc,32'h2de92c6f,32'h4a7484aa,32'h5cb0a9dc,32'h76f988da,
   32'h983e5152,32'ha831c66d,32'hb00327c8,32'hbf597fc7,32'hc6e00bf3,32'hd5a79147,32'h06ca6351,32'h14292967,
   32'h27b70a85,32'h2e1b2138,32'h4d2c6dfc,32'h53380d13,32'h650a7354,32'h766a0abb,32'h81c2c92e,32'h92722c85,
   32'ha2bfe8a1,32'ha81a664b,32'hc24b8b70,32'hc76c51a3,32'hd192e819,32'hd6990624,32'hf40e3585,32'h106aa070,
   32'h19a4c116,32'h1e376c08,32'h2748774c,32'h34b0bcb5,32'h391c0cb3,32'h4ed8aa4a,32'h5b9cca4f,32'h682e6ff3,
   32'h748f82ee,32'h78a5636f,32'h84c87814,32'h8cc70208,32'h90befffa,32'ha4506ceb,32'hbef9a3f7,32'hc67178f2
};


assign num_blocks = determine_num_blocks(NUM_OF_WORDS); 
assign tstep = (i - 1);

// Note : Function defined are for reference purpose. Feel free to add more functions or modify below.
// Function to determine number of blocks in memory to fetch
function logic [15:0] determine_num_blocks(input logic [31:0] size);
begin
  determine_num_blocks = ((size * 32) + (64 + 16) + 512) / 512;
  //$ceil(((size*32)+(64+16))/512)
end
endfunction

assign memory_clk = clk; 
assign memory_addr = present_addr + offset; //memory address is an output port and what we point at in memory (reading or writing)
// dont change memory address, only change presnt and next. 
// this will allow to set present addr = to the starting point of the input message
// if we want to read from this position, we can set the present addr to input_addr and set the offset to 0 - memory address will be pointing to first address of memory
// set the offset to grab next words. 
assign memory_we = enable_write; // if enable write is on or not 
assign memory_write_data = present_write_data; // when we want to write final, set enable write to 1, set present addr to wehre we want to write. we will be writing to hash address.


// SHA256 hash round
function logic [255:0] sha256_op(input logic [31:0] a, b, c, d, e, f, g, h, w,
                                 input logic [7:0] t);
    logic [31:0] S1, S0, ch, maj, t1, t2; // internal signals
begin
	//based on t
  S0 = ror(a,2) ^ ror(a, 13) ^ ror(a, 22);
  maj = (a & b) ^ (a & c) ^ (b & c);
  t2 = S0 +maj;
  S1 = ror(e, 6) ^ ror(e, 11) ^ ror(e, 25);
  ch = (e & f) ^ ((~e) & g);
  t1 = h + S1 + ch + k[t] + w;//
  sha256_op = {t1 + t2, a, b, c, d + t1, e, f, g};
end
endfunction

  function logic [31:0] word_expansion (input logic [31:0] w, input logic [7:0] t);
   logic [31:0] S1, S0;
    begin
       // if (t < 16) begin
        //    word_expansion = w[t];
        //end else 
      //if (t >= 16 && t <= 63) begin
            S0 = ror(w[t - 15], 7) ^ ror(w[t - 15], 18) ^ (w[t - 15] >> 3);
            S1 = ror(w[t - 2], 17) ^ ror(w[t - 2], 19) ^ (w[t - 2] >> 10);
            word_expansion = w[t - 16] + S0 + w[t - 7] + S1;
        //end
    end
endfunction
// Right Rotation Example : right rotate input x by r
// Lets say input x = 1111 ffff 2222 3333 4444 6666 7777 8888
// lets say r = 4
// x >> r  will result in : 0000 1111 ffff 2222 3333 4444 6666 7777 
// x << (32-r) will result in : 8888 0000 0000 0000 0000 0000 0000 0000
// final right rotate expression is = (x >> r) | (x << (32-r));
// (0000 1111 ffff 2222 3333 4444 6666 7777) | (8888 0000 0000 0000 0000 0000 0000 0000)
// final value after right rotate = 8888 1111 ffff 2222 3333 4444 6666 7777
// Right rotation function
function logic [31:0] ror(input logic [31:0] in,
                                  input logic [7:0] s);
begin
   ror = (in >> s) | (in << (32 - s)); 
end
endfunction


always_ff @(posedge clk, negedge rst_n)
begin
  if (!rst_n) begin
    enable_write <= 1'b0;
    state <= IDLE;
    enable_write <= 0;
  end 
  else case (state)
    IDLE: begin 
       if(start) begin
			hash0 <= 32'h6a09e667;
			hash1 <= 32'hbb67ae85;
			hash2 <= 32'h3c6ef372;
			hash3 <= 32'ha54ff53a;
			hash4 <= 32'h510e527f;
			hash5 <= 32'h9b05688c;
			hash6 <= 32'h1f83d9ab;
			hash7 <= 32'h5be0cd19; 
			
			A <= 32'h6a09e667;
			B <= 32'hbb67ae85;
			C <= 32'h3c6ef372;
			D <= 32'ha54ff53a;
			E <= 32'h510e527f;
			F <= 32'h9b05688c;
			G <= 32'h1f83d9ab;
			H <= 32'h5be0cd19; 
			
			present_addr <= input_addr;
			temp_write_addr <= hash_addr;
			enable_write <= 1'b0;
			offset <= 2'b0;
			i <= 0;
			j <= 0;
         	readHold <= 0;
			state <= READ;
       end
    end
    READ: begin
            $display("num_blocks: %d", num_blocks);

    if (offset < (num_blocks * 16) && readHold == 1) begin
        if (offset < NUM_OF_WORDS) begin
            message[offset] <= memory_read_data;
            offset <= offset + 1;
          	readHold <= 0;
        end else begin
            message[offset] <= (offset == NUM_OF_WORDS) ? 32'h80000000 :
                               (offset == ((num_blocks * 16) - 1)) ? 32 * NUM_OF_WORDS :
                               32'h0;
            offset <= offset + 1;
        end
        state <= READ;
    end else if (offset < (num_blocks * 16)) begin
        readHold <= readHold + 1;
        state <= READ;
    end else begin
        offset <= 0;
        i <= 0;
        readHold <= 1;
              //for (int i =0; i < 32; i++) $display("offset is: %d... message at offset is: %h",i,  message[i]);

      	//for (i = 0; i < 32; i = i + 1) begin
            //$display("message %d: %h %h", i, message[i], num_blocks);
				//end
        state <= BLOCK;
    end
end
    // SHA-256 FSM 
    // Get a BLOCK from the memory, COMPUTE Hash output using SHA256 function    
    // and write back hash value back to memory
    BLOCK: begin
    // Fetch message in 512-bit block size
    // For each 512-bit block, initiate hash value computation
    if (j < num_blocks) begin
        if (i < 64) begin
          if (i < 16) begin
            w[i] = message[i+j*16];
            i <= i + 1;
            state <= BLOCK;
            end
          else if (i >= 16)begin
            S0 = ror(w[i - 15], 7) ^ ror(w[i - 15], 18) ^ (w[i - 15] >> 3);
            S1 = ror(w[i - 2], 17) ^ ror(w[i - 2], 19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16] + S0 + w[i - 7] + S1;
             i <= i + 1;
            state <= BLOCK;
          end
            end
            else begin
                i <= 0;
                j <= j + 1;
                state <= COMPUTE;
            end
        end
    else begin
        lastHash[0] <= hash0;
			lastHash[1] <= hash1;
			lastHash[2] <= hash2;
			lastHash[3] <= hash3;
			lastHash[4] <= hash4;
			lastHash[5] <= hash5;
			lastHash[6] <= hash6;
			lastHash[7] <= hash7;
			enable_write <= 1;
			present_addr <= temp_write_addr;
			present_write_data <= hash0;
			state <= WRITE;
    end 
end


    // For each block compute hash function
    // Go back to BLOCK stage after each block hash computation is completed and if
    // there are still number of message blocks available in memory otherwise
    // move to WRITE stage
    COMPUTE: begin
	// 64 processing rounds steps for 512-bit block 
      if (i < 64) begin
          {A, B, C, D, E, F, G, H} <= sha256_op(A,B,C,D,E,F,G,H,w[i],i);
          $display("A = %h, B = %h, C = %h, D= %h, E = %h, F= %h, G = %h, H= %h", A, B, C, D, E, F, G, H);
				i <= i + 1;
				state <= COMPUTE;
		 end
		 else begin
		 hash0 <= A + hash0;
		 hash1 <= B + hash1;
		 hash2 <= C + hash2;
		 hash3 <= D + hash3;
		 hash4 <= E + hash4;
		 hash5 <= F + hash5;
		 hash6 <= G + hash6;
		 hash7 <= H + hash7;
		 
		 A <= A + hash0;
		 B <= B + hash1;
		 C <= C + hash2;
		 D <= D + hash3;
		 E <= E + hash4;
		 F <= F + hash5;
		 G <= G + hash6;
		 H <= H + hash7;
		 i <= 0;
		 state <= BLOCK;
     end
    end
	 

    // h0 to h7 each are 32 bit hashes, which makes up total 256 bit value
	// h0 to h7 after compute stage has final computed hash value
	// write back these h0 to h7 to memory starting from output_addr
    WRITE: begin
		if(offset < 8)begin
          $display("in the loop at the disp %d", lastHash[offset+1]);
			present_write_data <= lastHash[offset+1];
			offset <= offset + 1;
			state <= WRITE;
		end
		else begin
		state <= IDLE;
		end
    end
   endcase
  end

// Generate done when SHA256 hash computation has finished and moved to IDLE state
assign done = (state == IDLE);

endmodule