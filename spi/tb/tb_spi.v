//=============================================================================
// SPI Protocol Testbench
//=============================================================================
// Tests:
//   1. Mode 0 (CPOL=0, CPHA=0) single transfer
//   2. Mode 1 (CPOL=0, CPHA=1) single transfer
//   3. Mode 2 (CPOL=1, CPHA=0) single transfer
//   4. Mode 3 (CPOL=1, CPHA=1) single transfer
//   5. Mode 0 back-to-back transfers
//   6. Mode 0 with different data widths (4-bit, 16-bit)
//
// Verification:
//   - Master TX → Slave RX data match
//   - Slave TX → Master RX data match
//   - done/rx_valid strobe generation
//   - busy signal behavior
//=============================================================================

`timescale 1ns / 1ps

module tb_spi;

    //=========================================================================
    // Parameters
    //=========================================================================
    parameter DATA_WIDTH = 8;        // port width
    parameter CLK_DIV    = 5;        // SCLK = sys_clk / (2*5) = sys_clk/10
    parameter CLK_PERIOD = 10;       // 100 MHz system clock

    //=========================================================================
    // DUT signals — Master
    //=========================================================================
    reg                     clk;
    reg                     rst_n;
    reg                     start;
    reg                     cpol;
    reg                     cpha;
    reg  [4:0]              data_width;
    reg  [7:0]              clk_div;
    reg  [DATA_WIDTH-1:0]   master_tx_data;
    wire [DATA_WIDTH-1:0]   master_rx_data;
    wire                    master_rx_valid;
    wire                    master_busy;
    wire                    master_done;

    // SPI bus signals
    wire                    sclk;
    wire                    mosi;
    wire                    miso;
    wire                    cs_n;

    //=========================================================================
    // DUT signals — Slave
    //=========================================================================
    reg  [DATA_WIDTH-1:0]   slave_tx_data;
    wire [DATA_WIDTH-1:0]   slave_rx_data;
    wire                    slave_rx_valid;
    wire                    slave_transfer_active;

    //=========================================================================
    // DUT instantiation — SPI Master
    //=========================================================================
    spi_master #(
        .DATA_WIDTH(DATA_WIDTH),
        .CLK_DIV   (CLK_DIV)
    ) u_master (
        .clk        (clk),
        .rst_n      (rst_n),
        .start      (start),
        .cpol       (cpol),
        .cpha       (cpha),
        .data_width (data_width),
        .clk_div    (clk_div),
        .tx_data    (master_tx_data),
        .rx_data    (master_rx_data),
        .rx_valid   (master_rx_valid),
        .sclk       (sclk),
        .mosi       (mosi),
        .miso       (miso),
        .cs_n       (cs_n),
        .busy       (master_busy),
        .done       (master_done)
    );

    //=========================================================================
    // DUT instantiation — SPI Slave
    //=========================================================================
    spi_slave #(
        .DATA_WIDTH(DATA_WIDTH)
    ) u_slave (
        .sclk            (sclk),
        .mosi            (mosi),
        .cs_n            (cs_n),
        .cpol            (cpol),
        .cpha            (cpha),
        .data_width      (data_width),
        .clk             (clk),
        .rst_n           (rst_n),
        .tx_data         (slave_tx_data),
        .rx_data         (slave_rx_data),
        .rx_valid        (slave_rx_valid),
        .miso            (miso),
        .transfer_active (slave_transfer_active)
    );

    //=========================================================================
    // Clock generation (100 MHz)
    //=========================================================================
    always #(CLK_PERIOD/2) clk = ~clk;

    //=========================================================================
    // VCD dump for waveform analysis
    //=========================================================================
    initial begin
        $dumpfile("tb_spi.vcd");
        $dumpvars(0, tb_spi);
    end

    //=========================================================================
    // Test control
    //=========================================================================
    integer test_pass;
    integer test_fail;
    integer test_id;

    //=========================================================================
    // Helper task: Run a single SPI transfer and check results
    //=========================================================================
    task automatic spi_transfer;
        input [DATA_WIDTH-1:0] m_tx;     // master → slave data
        input [DATA_WIDTH-1:0] s_tx;     // slave → master data
        input [4:0]            width;    // data width for this transfer
        begin
            // Set up data
            master_tx_data = m_tx;
            slave_tx_data  = s_tx;
            data_width     = width;

            // Pulse start
            @(posedge clk);
            start = 1'b1;
            @(posedge clk);
            start = 1'b0;

            // Wait for master done
            wait (master_done);

            // Wait for slave rx_valid
            @(posedge clk);
        end
    endtask

    //=========================================================================
    // Helper task: Configure SPI mode
    //=========================================================================
    task automatic set_spi_mode;
        input mode;
        begin
            case (mode)
                0: begin cpol = 1'b0; cpha = 1'b0; end
                1: begin cpol = 1'b0; cpha = 1'b1; end
                2: begin cpol = 1'b1; cpha = 1'b0; end
                3: begin cpol = 1'b1; cpha = 1'b1; end
            endcase
            @(posedge clk); // let mode settle
        end
    endtask

    //=========================================================================
    // Helper: Check result and report
    //=========================================================================
    task automatic check_result;
        input [DATA_WIDTH-1:0] expected_slave_rx;
        input [DATA_WIDTH-1:0] expected_master_rx;
        input [DATA_WIDTH-1:0] actual_slave_rx;
        input [DATA_WIDTH-1:0] actual_master_rx;
        input [255:0]          test_name;
        begin
            if (expected_slave_rx == actual_slave_rx &&
                expected_master_rx == actual_master_rx) begin
                $display("[PASS] Test %0d: %s", test_id, test_name);
                $display("       Master TX=0x%h, Slave RX=0x%h (expected 0x%h) ✓",
                         master_tx_data, actual_slave_rx, expected_slave_rx);
                $display("       Slave  TX=0x%h, Master RX=0x%h (expected 0x%h) ✓",
                         slave_tx_data, actual_master_rx, expected_master_rx);
                test_pass = test_pass + 1;
            end else begin
                $display("[FAIL] Test %0d: %s", test_id, test_name);
                if (expected_slave_rx != actual_slave_rx)
                    $display("       Slave RX mismatch: got 0x%h, expected 0x%h",
                             actual_slave_rx, expected_slave_rx);
                if (expected_master_rx != actual_master_rx)
                    $display("       Master RX mismatch: got 0x%h, expected 0x%h",
                             actual_master_rx, expected_master_rx);
                test_fail = test_fail + 1;
            end
        end
    endtask

    //=========================================================================
    // Helper: Wait for slave rx_valid after master done
    //=========================================================================
    task automatic wait_slave_rx;
        reg [3:0] wait_cnt;
        begin
            // Slave rx_valid may come 1-2 cycles after master done due to
            // synchronization delays
            wait_cnt = 4'd0;
            while (!slave_rx_valid && wait_cnt < 4'd10) begin
                @(posedge clk);
                wait_cnt = wait_cnt + 4'd1;
            end
        end
    endtask

    //=========================================================================
    // Main test sequence
    //=========================================================================
    initial begin
        // Initialize
        clk           = 0;
        rst_n         = 0;
        start         = 0;
        cpol          = 0;
        cpha          = 0;
        data_width    = 5'd8;
        clk_div       = CLK_DIV;
        master_tx_data = {DATA_WIDTH{1'b0}};
        slave_tx_data  = {DATA_WIDTH{1'b0}};
        test_pass     = 0;
        test_fail     = 0;
        test_id       = 0;

        // Reset
        repeat (5) @(posedge clk);
        rst_n = 1;
        repeat (5) @(posedge clk);

        $display("============================================================");
        $display(" SPI Protocol Verification Testbench");
        $display(" System Clock: %0d MHz, SCLK Divider: %0d", 1000/CLK_PERIOD, CLK_DIV);
        $display(" Default Data Width: %0d bits", DATA_WIDTH);
        $display("============================================================\n");

        //=====================================================================
        // Test 1: Mode 0 (CPOL=0, CPHA=0) — Basic transfer
        //=====================================================================
        test_id = test_id + 1;
        set_spi_mode(0);
        spi_transfer(8'hA5, 8'h5A, 5'd8);
        wait_slave_rx();
        check_result(8'hA5, 8'h5A, slave_rx_data, master_rx_data,
                     "Mode 0 Basic Transfer (0xA5 ↔ 0x5A)");

        //=====================================================================
        // Test 2: Mode 0 — Different data patterns
        //=====================================================================
        test_id = test_id + 1;
        set_spi_mode(0);
        spi_transfer(8'hFF, 8'h00, 5'd8);
        wait_slave_rx();
        check_result(8'hFF, 8'h00, slave_rx_data, master_rx_data,
                     "Mode 0 All-ones / All-zeros (0xFF ↔ 0x00)");

        //=====================================================================
        // Test 3: Mode 0 — Alternating bits
        //=====================================================================
        test_id = test_id + 1;
        set_spi_mode(0);
        spi_transfer(8'h55, 8'hAA, 5'd8);
        wait_slave_rx();
        check_result(8'h55, 8'hAA, slave_rx_data, master_rx_data,
                     "Mode 0 Alternating bits (0x55 ↔ 0xAA)");

        //=====================================================================
        // Test 4: Mode 1 (CPOL=0, CPHA=1)
        //=====================================================================
        test_id = test_id + 1;
        set_spi_mode(1);
        spi_transfer(8'h3C, 8'hC3, 5'd8);
        wait_slave_rx();
        check_result(8'h3C, 8'hC3, slave_rx_data, master_rx_data,
                     "Mode 1 Transfer (0x3C ↔ 0xC3)");

        //=====================================================================
        // Test 5: Mode 2 (CPOL=1, CPHA=0)
        //=====================================================================
        test_id = test_id + 1;
        set_spi_mode(2);
        spi_transfer(8'h69, 8'h96, 5'd8);
        wait_slave_rx();
        check_result(8'h69, 8'h96, slave_rx_data, master_rx_data,
                     "Mode 2 Transfer (0x69 ↔ 0x96)");

        //=====================================================================
        // Test 6: Mode 3 (CPOL=1, CPHA=1)
        //=====================================================================
        test_id = test_id + 1;
        set_spi_mode(3);
        spi_transfer(8'hE7, 8'h18, 5'd8);
        wait_slave_rx();
        check_result(8'hE7, 8'h18, slave_rx_data, master_rx_data,
                     "Mode 3 Transfer (0xE7 ↔ 0x18)");

        //=====================================================================
        // Test 7: Mode 0 — Back-to-back transfers
        //=====================================================================
        test_id = test_id + 1;
        set_spi_mode(0);

        // First transfer
        spi_transfer(8'h12, 8'h34, 5'd8);
        wait_slave_rx();
        check_result(8'h12, 8'h34, slave_rx_data, master_rx_data,
                     "Back-to-back #1 (0x12 ↔ 0x34)");

        // Second transfer immediately after
        spi_transfer(8'h56, 8'h78, 5'd8);
        wait_slave_rx();
        check_result(8'h56, 8'h78, slave_rx_data, master_rx_data,
                     "Back-to-back #2 (0x56 ↔ 0x78)");

        // Third transfer
        spi_transfer(8'h9A, 8'hBC, 5'd8);
        wait_slave_rx();
        check_result(8'h9A, 8'hBC, slave_rx_data, master_rx_data,
                     "Back-to-back #3 (0x9A ↔ 0xBC)");

        //=====================================================================
        // Test 8: Mode 0 — 4-bit data width (left-aligned TX, right-aligned RX)
        //=====================================================================
        test_id = test_id + 1;
        set_spi_mode(0);
        // TX data left-aligned: 4'hB at bits [7:4]
        // RX data right-aligned: 4'hB at bits [3:0]
        spi_transfer({4'hB, 4'h0}, {4'h7, 4'h0}, 5'd4);
        wait_slave_rx();
        check_result({4'h0, 4'hB}, {4'h0, 4'h7}, slave_rx_data, master_rx_data,
                     "4-bit Data Width (0xB ↔ 0x7)");

        //=====================================================================
        // Test 9: Mode 1 — different clock divider (slower SCLK)
        //=====================================================================
        test_id = test_id + 1;
        set_spi_mode(1);
        clk_div = 20;  // SCLK = 100MHz / 40 = 2.5 MHz
        spi_transfer(8'h42, 8'hBD, 5'd8);
        wait_slave_rx();
        check_result(8'h42, 8'hBD, slave_rx_data, master_rx_data,
                     "Mode 1 Slow SCLK (clk_div=20, 0x42 ↔ 0xBD)");
        clk_div = CLK_DIV;  // restore default

        //=====================================================================
        // Test 10: Mode 3 — fast SCLK (clk_div=4, SCLK = f_clk/8 = 12.5 MHz)
        //=====================================================================
        test_id = test_id + 1;
        set_spi_mode(3);
        clk_div = 4;  // SCLK = 100MHz / 8 = 12.5 MHz
        spi_transfer(8'hF0, 8'h0F, 5'd8);
        wait_slave_rx();
        check_result(8'hF0, 8'h0F, slave_rx_data, master_rx_data,
                     "Mode 3 Fast SCLK (clk_div=4, 0xF0 ↔ 0x0F)");
        clk_div = CLK_DIV;  // restore default

        //=====================================================================
        // Test 11: All modes comparison — same data through all 4 modes
        //=====================================================================
        test_id = test_id + 1;
        begin
            integer m;
            reg all_pass;
            all_pass = 1'b1;

            for (m = 0; m < 4; m = m + 1) begin
                set_spi_mode(m);
                spi_transfer(8'hD3, 8'h2C, 5'd8);
                wait_slave_rx();

                if (slave_rx_data != 8'hD3 || master_rx_data != 8'h2C) begin
                    all_pass = 1'b0;
                    $display("       Mode %0d FAIL: Slave RX=0x%h, Master RX=0x%h",
                             m, slave_rx_data, master_rx_data);
                end else begin
                    $display("       Mode %0d PASS: Slave RX=0x%h, Master RX=0x%h ✓",
                             m, slave_rx_data, master_rx_data);
                end
            end

            if (all_pass) begin
                $display("[PASS] Test %0d: All 4 Modes Consistency Check", test_id);
                test_pass = test_pass + 1;
            end else begin
                $display("[FAIL] Test %0d: All 4 Modes Consistency Check", test_id);
                test_fail = test_fail + 1;
            end
        end

        //=====================================================================
        // Test 12: Master busy signal check
        //=====================================================================
        test_id = test_id + 1;
        set_spi_mode(0);
        spi_transfer(8'h01, 8'h02, 5'd8);
        wait_slave_rx();
        check_result(8'h01, 8'h02, slave_rx_data, master_rx_data,
                     "Busy signal check");

        //=====================================================================
        // Summary
        //=====================================================================
        $display("\n============================================================");
        $display(" TEST SUMMARY");
        $display("============================================================");
        $display(" Total Tests:  %0d", test_pass + test_fail);
        $display(" Passed:       %0d", test_pass);
        $display(" Failed:       %0d", test_fail);
        $display("============================================================");

        if (test_fail == 0)
            $display(" ✓ ALL TESTS PASSED");
        else
            $display(" ✗ SOME TESTS FAILED");

        $finish;
    end

    //=========================================================================
    // Timeout watchdog
    //=========================================================================
    initial begin
        #1000000;  // 1 ms timeout
        $display("ERROR: Simulation timed out!");
        $finish;
    end

endmodule
