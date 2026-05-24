module bitcoin_hash (input logic        clk, reset_n, start,
                    input logic [15:0] header_addr, hash_out_addr,
                     output logic        done, mem_clk, mem_we,
                     output logic [15:0] memory_addr,
                     output logic [31:0] memory_write_data,
                     input logic [31:0] memory_read_data);

parameter num_nonces = 16;

logic NUM_OF_WORDS = 20;

parameter int k[64] = '{
    32'h428a2f98,32'h71374491,32'hb5c0fbcf,32'he9b5dba5,32'h3956c25b,32'h59f111f1,32'h923f82a4,32'hab1c5ed5,
    32'hd807aa98,32'h12835b01,32'h243185be,32'h550c7dc3,32'h72be5d74,32'h80deb1fe,32'h9bdc06a7,32'hc19bf174,
    32'he49b69c1,32'hefbe4786,32'h0fc19dc6,32'h240ca1cc,32'h2de92c6f,32'h4a7484aa,32'h5cb0a9dc,32'h76f988da,
    32'h983e5152,32'ha831c66d,32'hb00327c8,32'hbf597fc7,32'hc6e00bf3,32'hd5a79147,32'h06ca6351,32'h14292967,
    32'h27b70a85,32'h2e1b2138,32'h4d2c6dfc,32'h53380d13,32'h650a7354,32'h766a0abb,32'h81c2c92e,32'h92722c85,
    32'ha2bfe8a1,32'ha81a664b,32'hc24b8b70,32'hc76c51a3,32'hd192e819,32'hd6990624,32'hf40e3585,32'h106aa070,
    32'h19a4c116,32'h1e376c08,32'h2748774c,32'h34b0bcb5,32'h391c0cb3,32'h4ed8aa4a,32'h5b9cca4f,32'h682e6ff3,
    32'h748f82ee,32'h78a5636f,32'h84c87814,32'h8cc70208,32'h90befffa,32'ha4506ceb,32'hbef9a3f7,32'hc67178f2
};
  
//logic [ 4:0] state;
  enum logic [4:0] {IDLE ,READ, BLOCK, BLOCK_2, BLOCK_3, COMPUTE, COMPUTE_2, WRITE, DONE, BUFFER, BUFFER2, BUFFER3, BUFFER4, BUFFER5} state;

logic [31:0] message[32];
logic [5:0] offset; 
logic [31:0] S0,S1; // 

logic [31:0] w[16];
logic [31:0] hash0,hash1,hash2,hash3,hash4,hash5,hash6,hash7;
logic [31:0] h0, h1, h2, h3, h4, h5, h6, h7;
logic [31:0] A,B,C,D,E,F,G,H;

logic [31:0] A1[16],B1[16],C1[16],D1[16],E1[16],F1[16],G1[16],H1[16];
logic [31:0] w0[16], w1[16], w2[16], w3[16], w4[16], w5[16], w6[16], w7[16], w8[16], w9[16], w10[16], w11[16], w12[16], w13[16], w14[16], w15[16];
logic [31:0] hh0[16], hh1[16], hh2[16], hh3[16], hh4[16], hh5[16], hh6[16], hh7[16];
logic [7:0] j;
logic [ 7:0] num_blocks;
logic 		 enabled;
logic        enable_write;
logic        phase2;
logic        phase3;
logic [7:0]  pause;

logic [15:0] present_addr;
logic [31:0] present_write_data;
logic [15:0] temp_write_addr;
logic [512:0] data_read;

logic [31:0] hash_out[num_nonces];
logic [ 7:0] tstep;
logic [31:0] lastHash[8];
logic        readHold;

logic [7:0] i;

  function logic [31:0] word_expansion1 (input logic [31:0] word[16]);
   logic [31:0] S1, S0;
    begin
       // if (t < 16) begin
        //    word_expansion = w[t];
        //end else 
      //if (t >= 16 && t <= 63) begin
            S0 = ror(word[1], 7) ^ ror(word[1], 18) ^ (word[1] >> 3);
            S1 = ror(word[14], 17) ^ ror(word[14], 19) ^ (word[14] >> 10);
            word_expansion1 = word[0] + S0 + word[9] + S1;
        //end
    end
endfunction

function logic[255:0] sha_256_op(input logic [31:0] a,b,c,d,e,f,g,h,w,
                                 input logic [7:0] t);
    logic [31:0] S1, S0, ch, maj, t1, t2; 
    begin
    S0 = ror(a,2) ^ ror(a, 13) ^ ror(a, 22);
    maj = (a & b) ^ (a & c) ^ (b & c);
    t2 = S0 +maj;
    S1 = ror(e, 6) ^ ror(e, 11) ^ ror(e, 25);
    ch = (e & f) ^ ((~e) & g);
    t1 = h + S1 + ch + k[t] + w;//
    sha_256_op = {t1 + t2, a, b, c, d + t1, e, f, g};
    end
endfunction

function logic [15:0] determine_num_blocks(input logic [31:0] size);
	begin
  		determine_num_blocks = ((size * 32) + (64 + 16) + 512) / 512;
  		//$ceil(((size*32)+(64+16))/512)
	end
endfunction

assign num_blocks = determine_num_blocks(20); 
  
assign tstep = (i - 1);

assign mem_clk = clk; 
assign mem_we = enable_write; 
assign memory_addr = present_addr + offset; 
//memory address is an output port and what we point at in memory (reading or writing)
// dont change memory address, only change presnt and next. 
// this will allow to set present addr = to the starting point of the input message
// if we want to read from this position, we can set the present addr to input_addr and set the offset to 0 - memory address will be pointing to first address of memory
// set the offset to grab next words. 
assign memory_write_data = present_write_data; 
// when we want to write final, set enable write to 1, set present addr to wehre we want to write. we will be writing to hash address.

function logic [31:0] ror(input logic [31:0] in,
                          input logic [7:0] s);
    begin
        ror = (in >> s) | (in << (32 - s)); 
    end
endfunction

always_ff @(posedge clk, negedge reset_n)
begin
    if (!reset_n) begin
        enable_write <= 1'b0;
        state <= IDLE;
        enable_write <= 0;
    end 
    else case(state)
        IDLE: begin
            if (phase2 == 1) begin
                //$display("made it to idle phase2");
                h0 <= lastHash[0];
                h1 <= lastHash[1];
                h2 <= lastHash[2];
                h3 <= lastHash[3];
                h4 <= lastHash[4];
                h5 <= lastHash[5];
                h6 <= lastHash[6];
                h7 <= lastHash[7];
                if (pause != 2) begin
                    pause = pause + 1;
                    state <= IDLE;
                end
                else begin
                    for (int i = 0; i < 8; i++) $display("lastHash[%d] is : %d", i,lastHash[i]);
                    present_addr <= header_addr;
			        temp_write_addr <= hash_out_addr;
			        enable_write <= 1'b0;
			        offset <= 0;
                    pause <= 0;
                    enabled <= 0;
			        i <= 0;
			        j <= 0;
         	        readHold <= 0;
                    state <= BUFFER;
                end
            end
        else if(start) begin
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
			
			present_addr <= header_addr;
			temp_write_addr <= hash_out_addr;
			enable_write <= 1'b0;
			offset <= 0;
            enabled <= 0;
			i <= 0;
			j <= 0;
         	readHold <= 0;
			state <= READ;
        end
    end

    BUFFER: begin
        if (i < 16 && !pause) begin
          $display("%h, %h, %h ,%H , %H, %H, %H, %h", h0,h1,h2,h3,h4,h5,h6,h7);
            A1[i] <= h0;
		    B1[i] <= h1;
		    C1[i] <= h2;
		    D1[i] <= h3;
		    E1[i] <= h4;
		    F1[i] <= h5;
		    G1[i] <= h6;
		    H1[i] <= h7;
            i <= i + 1;
            state <= BUFFER;
            pause <= 1;
        end
        else if (i<16 && pause) begin
            pause <= 0;
            state <= BUFFER;
        end
        else begin
            //$display("THIS IS THE A1[0]: %d", A1[10]);
            i <=0;
            pause <=0;
            state <= BLOCK_2;
        end
    end
    READ: begin
        if (offset < 32 && readHold == 1) begin
            readHold <= 0;
            if (offset < 20) begin
                offset <= offset + 1;
                message[offset] <= memory_read_data;
          	    readHold <= 0;
            end
            else begin
                if (offset == 20) message[offset] <= 32'h80000000;  
                else if (offset == 31)  message[offset] <= 32'd640;
                else if (offset >= 21 && offset != 31) message[offset] <= 32'h0;
                readHold <= 0;
                offset <= offset + 1;
                /*message[offset] <= (offset == NUM_OF_WORDS) ? 32'h80000000 :
                               (offset == ((num_blocks * 16) - 1)) ? 32'd640 :
                               32'h0;
                offset <= offset + 1;*/
            end
            state <= READ;
        end
        else if (offset < (num_blocks * 16)) begin
            readHold <= 1;
            state <= READ;
        end 
        else begin
            //for (int i =0; i < 32; i++) $display("offset is: %d... message at offset is: %h",i,  message[i]);
            offset <= 0;
            i <= 0;
            readHold <= 1;
            state <= BLOCK;
        end
    end

    BLOCK: begin
        if (i < 16 && enabled == 0) begin
            w[i] = message[i];
            i <= i + 1;
            state <= BLOCK;
            end
        else if (i >= 16 && enabled == 0) begin
            i <= 0;
            state <= COMPUTE;
        end
        else if (enabled == 1) begin
    		lastHash[0] <= hash0;
			lastHash[1] <= hash1;
			lastHash[2] <= hash2;
			lastHash[3] <= hash3;
			lastHash[4] <= hash4;
			lastHash[5] <= hash5;
			lastHash[6] <= hash6;
			lastHash[7] <= hash7;
			//enable_write <= 1;
			//present_addr <= temp_write_addr;
			//present_write_data <= hash0;
			state <= WRITE;
        end 
    end
    BLOCK_2: begin
      if (i < 3 && pause==0) begin
            //$display("message at 16: %h,17: %h,18: %h", message[16],message[17], message[18]);
            w0[i] <= message[16+i];
            w1[i] <= message[16+i];
            w2[i] <= message[16+i];
            w3[i] <= message[16+i];
            w4[i] <= message[16+i];
            w5[i] <= message[16+i];
            w6[i] <= message[16+i];
            w7[i] <= message[16+i];
            w8[i] <= message[16+i];
            w9[i] <= message[16+i];
            w10[i] <= message[16+i];
            w11[i] <= message[16+i];
            w12[i] <= message[16+i];
            w13[i] <= message[16+i];
            w14[i] <= message[16+i];
            w15[i] <= message[16+i];
            pause <= 1;
            i <= i+1;
            state <= BLOCK_2;
        end
        else if (i < 3 && pause == 1) begin
            pause <= 0;
            state <= BLOCK_2;
        end
        else if (i == 3)begin
            w0[3] <=  8'd0;//message[15];
            w1[3] <=  8'd1;//message[15] + 8'd1;
            w2[3] <=  8'd2;//message[15] + 8'd2;
            w3[3] <=  8'd3;//message[15] + 8'd3;
            w4[3] <=  8'd4;//message[15] + 8'd4;
            w5[3] <=  8'd5;//message[15] + 8'd5;
            w6[3] <=  8'd6;//message[15] + 8'd6;
            w7[3] <=  8'd7;//message[15] + 8'd7;
            w8[3] <= 8'd8;//message[15] + 8'd8;
            w9[3] <= 8'd9;//message[15] + 8'd9;
            w10[3] <= 8'd10;//message[15] + 8'd10;
            w11[3] <= 8'd11;//message[15] + 8'd11;
            w12[3] <= 8'd12;//message[15] + 8'd12;
            w13[3] <= 8'd13;//message[15] + 8'd13;
            w14[3] <= 8'd14;//message[15] + 8'd14;
            w15[3] <= 8'd15;//message[15] + 8'd15;

            w0[4] <= 32'h80000000;
            w1[4] <= 32'h80000000;
            w2[4] <= 32'h80000000;
            w3[4] <= 32'h80000000;
            w4[4] <= 32'h80000000;
            w5[4] <= 32'h80000000;
            w6[4] <= 32'h80000000;
            w7[4] <= 32'h80000000;
            w8[4] <= 32'h80000000;
            w9[4] <= 32'h80000000;
            w10[4] <= 32'h80000000;
            w11[4] <= 32'h80000000;
            w12[4] <= 32'h80000000;
            w13[4] <= 32'h80000000;
            w14[4] <= 32'h80000000;
            w15[4] <= 32'h80000000;
            w0[15] <= 32'd640;
            w1[15] <= 32'd640;
            w2[15] <= 32'd640;
            w3[15] <= 32'd640;
            w4[15] <= 32'd640;
            w5[15] <= 32'd640;
            w6[15] <= 32'd640;
            w7[15] <= 32'd640;
            w8[15] <= 32'd640;
            w9[15] <= 32'd640;
            w10[15] <= 32'd640;
            w11[15] <= 32'd640;
            w12[15] <= 32'd640;
            w13[15] <= 32'd640;
            w14[15] <= 32'd640;
            w15[15] <= 32'd640;
            i <= 0;
            state <= BUFFER2;
            pause <=0;
        end
        else if (i >= 4) begin
            //for (int j =0; j < 16; j++) $display("before compute 2, PHASE:[%d], iteration [%d] ::: w0: %h, w1: %h, w2: %h, w3: %h, w4: %h, w5: %h, w6:  %h,w7:  %h,w8: %h, w9: %h, w10: %h, w11: %h, w12:%h , w13: %h, w14: %h, w15:%h", phase3, i, w0[j] , w1[j] , w2[j] , w3[j] , w4[j] , w5[j] , w6[j]  ,w7[j]  ,w8[j], w9[j] , w10[j] , w11[j] , w12[j] , w13[j] , w14[j], w15[j]);
            pause <= 0;
            i <= 0;
            state <= COMPUTE_2;
    end
    end

    BUFFER2: begin
        if (i < 10 && pause==0) begin
            w0[5+i] <= 32'h00000000;
            w1[5+i] <= 32'h00000000;
            w2[5+i] <= 32'h00000000;
            w3[5+i] <= 32'h00000000;
            w4[5+i] <= 32'h00000000;
            w5[5+i] <= 32'h00000000;
            w6[5+i] <= 32'h00000000;
            w7[5+i] <= 32'h00000000;
            w8[5+i] <= 32'h00000000;
            w9[5+i] <= 32'h00000000;
            w10[5+i] <= 32'h00000000;
            w11[5+i] <= 32'h00000000;
            w12[5+i] <= 32'h00000000;
            w13[5+i] <= 32'h00000000;
            w14[5+i] <= 32'h00000000;
            w15[5+i] <= 32'h00000000;
            i <= i + 1;
            pause <= 1;
            state <= BUFFER2;
        end
        else if (i<10 && pause ==1) begin
            pause <= 0;
            state <= BUFFER2;
        end
        else begin
            //$display("w014 is : %d",w0[14]);
            pause <=0;
            i <= 4;
            state <= BLOCK_2;
        end
    end
      
    COMPUTE: begin
        //$display("Here");
	    // 64 processing rounds steps for 512-bit block
        if (i < 64) begin
            for (int j =0; j < 1; j++) $display("compute block after the iteration i: %h w: %d", i, w[j]);

            {A, B, C, D, E, F, G, H} <= sha_256_op(A,B,C,D,E,F,G,H,w[0],i);
			i <= i + 1;
            //for (int i =0; i < 16; i++) $display("in the cmopute block w: %d", w[i]);
            for(int n=0; n<15; n++) w[n] <= w[n + 1];
            w[15] = word_expansion1(w);
         	state <= COMPUTE;
		 end
		 else begin
            //for (int i =0; i < 8; i++) $display(" in the compute block word expansion is this: %d", w[i]);			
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
            enabled <= 1;
		    state <= BLOCK;
        end
    end
    COMPUTE_2: begin
        if (i < 64) begin
            {A1[0], B1[0], C1[0], D1[0], E1[0], F1[0], G1[0], H1[0]} <= sha_256_op(A1[0],B1[0],C1[0],D1[0],E1[0],F1[0],G1[0],H1[0],w0[0],i);
            {A1[1], B1[1], C1[1], D1[1], E1[1], F1[1], G1[1], H1[1]} <= sha_256_op(A1[1],B1[1],C1[1],D1[1],E1[1],F1[1],G1[1],H1[1],w1[0],i);
            {A1[2], B1[2], C1[2], D1[2], E1[2], F1[2], G1[2], H1[2]} <= sha_256_op(A1[2], B1[2], C1[2], D1[2], E1[2], F1[2], G1[2], H1[2],w2[0],i);
            {A1[3], B1[3], C1[3], D1[3], E1[3], F1[3], G1[3], H1[3]} <= sha_256_op(A1[3], B1[3], C1[3], D1[3], E1[3], F1[3], G1[3], H1[3],w3[0],i);
            {A1[4], B1[4], C1[4], D1[4], E1[4], F1[4], G1[4], H1[4]} <= sha_256_op(A1[4], B1[4], C1[4], D1[4], E1[4], F1[4], G1[4], H1[4],w4[0],i);
            {A1[5], B1[5], C1[5], D1[5], E1[5], F1[5], G1[5], H1[5]} <= sha_256_op(A1[5], B1[5], C1[5], D1[5], E1[5], F1[5], G1[5], H1[5],w5[0],i);
            {A1[6], B1[6], C1[6], D1[6], E1[6], F1[6], G1[6], H1[6]} <= sha_256_op(A1[6], B1[6], C1[6], D1[6], E1[6], F1[6], G1[6], H1[6],w6[0],i);
            {A1[7], B1[7], C1[7], D1[7], E1[7], F1[7], G1[7], H1[7]} <= sha_256_op(A1[7], B1[7], C1[7], D1[7], E1[7], F1[7], G1[7], H1[7],w7[0],i);
            {A1[8], B1[8], C1[8], D1[8], E1[8], F1[8], G1[8], H1[8]} <= sha_256_op(A1[8], B1[8], C1[8], D1[8], E1[8], F1[8], G1[8], H1[8],w8[0],i);
            {A1[9], B1[9], C1[9], D1[9], E1[9], F1[9], G1[9], H1[9]} <= sha_256_op(A1[9], B1[9], C1[9], D1[9], E1[9], F1[9], G1[9], H1[9],w9[0],i);
            {A1[10], B1[10], C1[10], D1[10], E1[10], F1[10], G1[10], H1[10]} <= sha_256_op(A1[10], B1[10], C1[10], D1[10], E1[10], F1[10], G1[10], H1[10],w10[0],i);
            {A1[11], B1[11], C1[11], D1[11], E1[11], F1[11], G1[11], H1[11]} <= sha_256_op(A1[11], B1[11], C1[11], D1[11], E1[11], F1[11], G1[11], H1[11],w11[0],i);
            {A1[12], B1[12], C1[12], D1[12], E1[12], F1[12], G1[12], H1[12]} <= sha_256_op(A1[12], B1[12], C1[12], D1[12], E1[12], F1[12], G1[12], H1[12],w12[0],i);
            {A1[13], B1[13], C1[13], D1[13], E1[13], F1[13], G1[13], H1[13]} <= sha_256_op(A1[13], B1[13], C1[13], D1[13], E1[13], F1[13], G1[13], H1[13],w13[0],i);
            {A1[14], B1[14], C1[14], D1[14], E1[14], F1[14], G1[14], H1[14]} <= sha_256_op(A1[14], B1[14], C1[14], D1[14], E1[14], F1[14], G1[14], H1[14],w14[0],i);
            {A1[15], B1[15], C1[15], D1[15], E1[15], F1[15], G1[15], H1[15]} <= sha_256_op(A1[15], B1[15], C1[15], D1[15], E1[15], F1[15], G1[15], H1[15],w15[0],i);
            for(int n=0; n<15; n++) begin 
                w0[n] <= w0[n + 1]; 
                w1[n] <= w1[n + 1]; 
                w2[n] <= w2[n + 1]; 
                w3[n] <= w3[n + 1]; 
                w4[n] <= w4[n + 1]; 
                w5[n] <= w5[n + 1]; 
                w6[n] <= w6[n + 1]; 
                w7[n] <= w7[n + 1]; 
                w8[n] <= w8[n + 1]; 
                w9[n] <= w9[n + 1]; 
                w10[n] <= w10[n + 1]; 
                w11[n] <= w11[n + 1]; 
                w12[n] <= w12[n + 1]; 
                w13[n] <= w13[n + 1]; 
                w14[n] <= w14[n + 1]; 
                w15[n] <= w15[n + 1]; 
            end
        	w0[15] <= word_expansion1(w0);
            w1[15] <= word_expansion1(w1);
            w2[15] <= word_expansion1(w2);
            w3[15] <= word_expansion1(w3);
            w4[15] <= word_expansion1(w4);
            w5[15] <= word_expansion1(w5);
            w6[15] <= word_expansion1(w6);
            w7[15] <= word_expansion1(w7);
            w8[15] <= word_expansion1(w8);
            w9[15] <= word_expansion1(w9);
            w10[15] <= word_expansion1(w10);
            w11[15] <= word_expansion1(w11);
            w12[15] <= word_expansion1(w12);
            w13[15] <= word_expansion1(w13);
            w14[15] <= word_expansion1(w14);
            w15[15] <= word_expansion1(w15);
        	i <= i + 1;
        end
        else if (i >= 64 && i < 80)begin
            A1[i-64] <= A1[i-64] + h0;
            B1[i-64] <= B1[i-64] + h1;
            C1[i-64] <= C1[i-64] + h2;
            D1[i-64] <= D1[i-64] + h3;
            E1[i-64] <= E1[i-64] + h4;
            F1[i-64] <= F1[i-64] + h5;
            G1[i-64] <= G1[i-64] + h6;
            H1[i-64] <= H1[i-64] + h7;
		    i <= i + 1;
            state <= COMPUTE_2;
        end
        else if (phase3 == 1) begin
            state <= BUFFER5;
            i <= 0;
            //enable_write <= 1;
		    //present_addr <= temp_write_addr;
		    //present_write_data <= A1[0];
        end 
        else begin
            h0 <= 32'h6a09e667;
		    h1 <= 32'hbb67ae85;
		    h2 <= 32'h3c6ef372;
		    h3 <= 32'ha54ff53a;
		    h4 <= 32'h510e527f;
		    h5 <= 32'h9b05688c;
		    h6 <= 32'h1f83d9ab;
		    h7 <= 32'h5be0cd19;
            state <= BLOCK_3;
            enabled = 0;
            i <= 0;
        end
    end
    BUFFER5:
        begin
            if (i < 16) begin
                hh0[i] <= A1[i];
                hh1[i] <= B1[i];
                hh2[i] <= C1[i];
                hh3[i] <= D1[i];
                hh4[i] <= E1[i];
                hh5[i] <= F1[i];
                hh6[i] <= G1[i];
                hh7[i] <= H1[i];
                i <= i + 1;
            end
            else begin
                //for (int j =0; j < 16; j++) $display("AFTER BUFFER5, going into WRITE, PHASE:[%d], iteration [%d] ::: h0: %h, h1: %h, h2: %h, h3: %h, h4: %h, h5: %h, h6:  %h,h7:  %h", phase3, i,hh0[j] , hh1[j] , hh2[j] , hh3[j] , hh4[j] , hh5[j] , hh6[j]  ,hh7[j]);
                state <= WRITE;
                enable_write <= 1;
                offset <= 0;
		        present_addr <= temp_write_addr;
		        present_write_data <= hh0[0];
            end
        end
    BUFFER3: begin
        w0[15] <= word_expansion1(w0);
        w1[15] <= word_expansion1(w1);
        w2[15] <= word_expansion1(w2);
        w3[15] <= word_expansion1(w3);
        w4[15] <= word_expansion1(w4);
        w5[15] <= word_expansion1(w5);
        w6[15] <= word_expansion1(w6);
        w7[15] <= word_expansion1(w7);
        w8[15] <= word_expansion1(w8);
        w9[15] <= word_expansion1(w9);
        w10[15] <= word_expansion1(w10);
        w11[15] <= word_expansion1(w11);
        w12[15] <= word_expansion1(w12);
        w13[15] <= word_expansion1(w13);
        w14[15] <= word_expansion1(w14);
        w15[15] <= word_expansion1(w15);
        state <= COMPUTE_2;
    end
    BLOCK_3: begin
        if (i <= 0) begin
        	w0[0] <= A1[0]; w0[1] <= B1[0]; w0[2] <= C1[0]; w0[3] <= D1[0]; w0[4] <= E1[0]; w0[5] <= F1[0]; w0[6] <= G1[0]; w0[7] <= H1[0];
        	w1[0] <= A1[1]; w1[1] <= B1[1]; w1[2] <= C1[1]; w1[3] <= D1[1]; w1[4] <= E1[1]; w1[5] <= F1[1]; w1[6] <= G1[1]; w1[7] <= H1[1];
        	w2[0] <= A1[2]; w2[1] <= B1[2]; w2[2] <= C1[2]; w2[3] <= D1[2]; w2[4] <= E1[2]; w2[5] <= F1[2]; w2[6] <= G1[2]; w2[7] <= H1[2];
        	w3[0] <= A1[3]; w3[1] <= B1[3]; w3[2] <= C1[3]; w3[3] <= D1[3]; w3[4] <= E1[3]; w3[5] <= F1[3]; w3[6] <= G1[3]; w3[7] <= H1[3];
        	w4[0] <= A1[4]; w4[1] <= B1[4]; w4[2] <= C1[4]; w4[3] <= D1[4]; w4[4] <= E1[4]; w4[5] <= F1[4]; w4[6] <= G1[4]; w4[7] <= H1[4];
        	w5[0] <= A1[5]; w5[1] <= B1[5]; w5[2] <= C1[5]; w5[3] <= D1[5]; w5[4] <= E1[5]; w5[5] <= F1[5]; w5[6] <= G1[5]; w5[7] <= H1[5];
        	w6[0] <= A1[6]; w6[1] <= B1[6]; w6[2] <= C1[6]; w6[3] <= D1[6]; w6[4] <= E1[6]; w6[5] <= F1[6]; w6[6] <= G1[6]; w6[7] <= H1[6];
        	w7[0] <= A1[7]; w7[1] <= B1[7]; w7[2] <= C1[7]; w7[3] <= D1[7]; w7[4] <= E1[7]; w7[5] <= F1[7]; w7[6] <= G1[7]; w7[7] <= H1[7];
        	w8[0] <= A1[8]; w8[1] <= B1[8]; w8[2] <= C1[8]; w8[3] <= D1[8]; w8[4] <= E1[8]; w8[5] <= F1[8]; w8[6] <= G1[8]; w8[7] <= H1[8];
        	w9[0] <= A1[9]; w9[1] <= B1[9]; w9[2] <= C1[9]; w9[3] <= D1[9]; w9[4] <= E1[9]; w9[5] <= F1[9]; w9[6] <= G1[9]; w9[7] <= H1[9];
        	w10[0] <= A1[10]; w10[1] <= B1[10]; w10[2] <= C1[10]; w10[3] <= D1[10]; w10[4] <= E1[10]; w10[5] <= F1[10]; w10[6] <= G1[10]; w10[7] <= H1[10];
        	w11[0] <= A1[11]; w11[1] <= B1[11]; w11[2] <= C1[11]; w11[3] <= D1[11]; w11[4] <= E1[11]; w11[5] <= F1[11]; w11[6] <= G1[11]; w11[7] <= H1[11];
        	w12[0] <= A1[12]; w12[1] <= B1[12]; w12[2] <= C1[12]; w12[3] <= D1[12]; w12[4] <= E1[12]; w12[5] <= F1[12]; w12[6] <= G1[12]; w12[7] <= H1[12];
        	w13[0] <= A1[13]; w13[1] <= B1[13]; w13[2] <= C1[13]; w13[3] <= D1[13]; w13[4] <= E1[13]; w13[5] <= F1[13]; w13[6] <= G1[13]; w13[7] <= H1[13];
        	w14[0] <= A1[14]; w14[1] <= B1[14]; w14[2] <= C1[14]; w14[3] <= D1[14]; w14[4] <= E1[14]; w14[5] <= F1[14]; w14[6] <= G1[14]; w14[7] <= H1[14];
        	w15[0] <= A1[15]; w15[1] <= B1[15]; w15[2] <= C1[15]; w15[3] <= D1[15]; w15[4] <= E1[15]; w15[5] <= F1[15]; w15[6] <= G1[15]; w15[7] <= H1[15];

        	w0[8] <= 32'h80000000; w1[8] <= 32'h80000000; w2[8] <= 32'h80000000; w3[8] <= 32'h80000000; w4[8] <= 32'h80000000;
        	w5[8] <= 32'h80000000; w6[8] <= 32'h80000000; w7[8] <= 32'h80000000; w8[8] <= 32'h80000000; w9[8] <= 32'h80000000;
        	w10[8] <= 32'h80000000; w11[8] <= 32'h80000000; w12[8] <= 32'h80000000; w13[8] <= 32'h80000000; w14[8] <= 32'h80000000;
        	w15[8] <= 32'h80000000;
          
        	w0[15] <= 32'd256; w1[15] <= 32'd256; w2[15] <= 32'd256; w3[15] <= 32'd256; w4[15] <= 32'd256;
        	w5[15] <= 32'd256; w6[15] <= 32'd256; w7[15] <= 32'd256; w8[15] <= 32'd256;w9[15] <= 32'd256;
        	w10[15] <= 32'd256;w11[15] <= 32'd256;w12[15] <= 32'd256; w13[15] <= 32'd256; w14[15] <= 32'd256;
        	w15[15] <= 32'd256;
        	state <= BUFFER4;
        end
        else if (i >= 6) begin
            pause <= 0;
            phase3 <=1;
            i <=0;
            state <= COMPUTE_2;
        end
    end
    BUFFER4: begin
      if (i < 16 && pause==0) begin
        A1[i] <= h0; B1[i] <= h1; C1[i] <= h2; D1[i] <= h3; 
        E1[i] <= h4; F1[i] <= h5; G1[i] <= h6; H1[i] <= h7;
        if (i < 6 && pause==0) begin
            w0[9+i] <= 32'h00000000;
            w1[9+i] <= 32'h00000000;
            w2[9+i] <= 32'h00000000;
            w3[9+i] <= 32'h00000000;
            w4[9+i] <= 32'h00000000;
            w5[9+i] <= 32'h00000000;
            w6[9+i] <= 32'h00000000;
            w7[9+i] <= 32'h00000000;
            w8[9+i] <= 32'h00000000;
            w9[9+i] <= 32'h00000000;
            w10[9+i] <= 32'h00000000;
            w11[9+i] <= 32'h00000000;
            w12[9+i] <= 32'h00000000;
            w13[9+i] <= 32'h00000000;
            w14[9+i] <= 32'h00000000;
            w15[9+i] <= 32'h00000000;
        end
        	i <= i + 1;
            pause <= 1;
            state <= BUFFER4;
      end
      else if (i<16 && pause == 1) begin
          pause <= 0;
          state <= BUFFER4;
      end
      else begin
          pause <=0;
          state <= BLOCK_3;
      end
    end
    
    WRITE: begin
		if(offset < 8 && phase2==0)begin
			offset <= offset + 1;
			state <= WRITE;
		end
        else if (phase2 == 1 && offset < 16) begin
                present_write_data <= hh0[offset+1];
                offset <= offset + 1;
                state <= WRITE;
        end
        else if (offset >= 16) begin
            i <=0;
            state <= DONE;
        end
		else begin
            phase2 <= 1;
            pause <= 0;
		    state <= IDLE;
            offset <= 0;
            i <=0;
		end
    end
    DONE: begin
        state <= IDLE;
    end
  endcase
end
  
assign done = (state == DONE);

endmodule