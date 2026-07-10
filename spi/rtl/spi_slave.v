//=============================================================================
// SPI Slave Controller (v5 — CPHA=1 CS-based MSB capture)
//=============================================================================
// CPHA=0: MSB captured on first SCLK sample edge (even edge).
// CPHA=1: MSB captured on CS falling edge. Remaining bits on SCLK edges.
//
// Edge type (same as master):
//   CPHA=0: even=0,2,4... = sample,  odd=1,3,5... = shift
//   CPHA=1: even=0,2,4... = shift,   odd=1,3,5... = sample
//
// Capture counter prevents extra SCLK captures beyond data_width.
//=============================================================================

module spi_slave #(
    parameter DATA_WIDTH = 8
) (
    input  wire                     sclk,
    input  wire                     mosi,
    input  wire                     cs_n,
    input  wire                     cpol,
    input  wire                     cpha,
    input  wire [4:0]               data_width,

    input  wire                     clk,
    input  wire                     rst_n,

    input  wire [DATA_WIDTH-1:0]    tx_data,
    output reg  [DATA_WIDTH-1:0]    rx_data,
    output reg                      rx_valid,

    output reg                      miso,

    output reg                      transfer_active
);

    //=========================================================================
    // 2-stage synchronizers
    //=========================================================================
    reg sclk_s1, sclk_s2;
    reg mosi_s1, mosi_s2;
    reg cs_n_s1, cs_n_s2;

    //=========================================================================
    // Internal registers
    //=========================================================================
    reg  [5:0]            edge_cnt;
    reg  [4:0]            cap_cnt;       // total captures (CS + SCLK)
    reg  [DATA_WIDTH-1:0] tx_shift;
    reg  [DATA_WIDTH-1:0] rx_shift;
    reg                   cs_active;

    // Edge type
    wire is_sample, is_shift;
    assign is_sample = (cpha == 1'b0) ? ~edge_cnt[0] : edge_cnt[0];
    assign is_shift  = ~is_sample;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sclk_s1  <= 1'b0;
            sclk_s2  <= 1'b0;
            mosi_s1  <= 1'b0;
            mosi_s1  <= 1'b0;
            cs_n_s1  <= 1'b1;
            cs_n_s2  <= 1'b1;

            edge_cnt        <= 6'd0;
            cap_cnt         <= 5'd0;
            tx_shift        <= {DATA_WIDTH{1'b0}};
            rx_shift        <= {DATA_WIDTH{1'b0}};
            miso            <= 1'b0;
            rx_data         <= {DATA_WIDTH{1'b0}};
            rx_valid        <= 1'b0;
            transfer_active <= 1'b0;
            cs_active       <= 1'b0;
        end else begin
            rx_valid <= 1'b0;

            //=============================================================
            // Synchronizer chain
            //=============================================================
            sclk_s1 <= sclk;
            sclk_s2 <= sclk_s1;
            mosi_s1 <= mosi;
            mosi_s2 <= mosi_s1;
            cs_n_s1 <= cs_n;
            cs_n_s2 <= cs_n_s1;

            //=============================================================
            // CS falling edge: start of transaction
            //=============================================================
            if (cs_n_s2 && !cs_n_s1) begin
                cs_active       <= 1'b1;
                transfer_active <= 1'b1;
                edge_cnt        <= 6'd0;
                tx_shift        <= tx_data;
                // Drive MSB on MISO
                miso            <= tx_data[DATA_WIDTH-1];

                // For CPHA=1: capture MOSI MSB on CS falling edge
                if (cpha == 1'b1) begin
                    rx_shift <= {{(DATA_WIDTH-1){1'b0}}, mosi_s1};
                    cap_cnt  <= 5'd1;
                end else begin
                    rx_shift <= {DATA_WIDTH{1'b0}};
                    cap_cnt  <= 5'd0;
                end
            end

            //=============================================================
            // SCLK edge: sample or shift (within CS active window)
            //=============================================================
            if (cs_active && (sclk_s1 != sclk_s2)) begin

                if (is_sample && (cap_cnt < data_width)) begin
                    rx_shift <= {rx_shift[DATA_WIDTH-2:0], mosi_s1};
                    cap_cnt  <= cap_cnt + 5'd1;
                end

                if (is_shift) begin
                    tx_shift <= {tx_shift[DATA_WIDTH-2:0], 1'b0};
                    miso     <= tx_shift[DATA_WIDTH-2];
                end

                edge_cnt <= edge_cnt + 6'd1;
            end

            //=============================================================
            // CS rising edge: end of transaction
            //=============================================================
            if (!cs_n_s2 && cs_n_s1) begin
                if (cs_active) begin
                    cs_active       <= 1'b0;
                    transfer_active <= 1'b0;
                    rx_data         <= rx_shift;
                    rx_valid        <= 1'b1;
                    miso            <= 1'b0;
                    edge_cnt        <= 6'd0;
                    cap_cnt         <= 5'd0;
                end
            end
        end
    end

endmodule
