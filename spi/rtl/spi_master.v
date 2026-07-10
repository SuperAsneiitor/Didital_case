//=============================================================================
// SPI Master Controller (v6 — CPHA=1 delayed MISO capture)
//=============================================================================
// SCLK edge counting for XFER:
//   CPHA=0: 2*DW total SCLK edges + LEAD + TRAIL
//   CPHA=1: 2*DW-1 SCLK edges + CS_WAIT (captures MISO MSB after slave responds)
//
// State flow:
//   CPHA=0: IDLE → LEAD → XFER → TRAIL → DONE
//   CPHA=1: IDLE → CS_WAIT → XFER → DONE
//=============================================================================

module spi_master #(
    parameter DATA_WIDTH = 8,
    parameter CLK_DIV    = 10
) (
    input  wire                     clk,
    input  wire                     rst_n,

    input  wire                     start,
    input  wire                     cpol,
    input  wire                     cpha,
    input  wire [4:0]               data_width,
    input  wire [7:0]               clk_div,

    input  wire [DATA_WIDTH-1:0]    tx_data,
    output reg  [DATA_WIDTH-1:0]    rx_data,
    output reg                      rx_valid,

    output reg                      sclk,
    output reg                      mosi,
    input  wire                     miso,
    output reg                      cs_n,

    output reg                      busy,
    output reg                      done
);

    localparam ST_IDLE   = 3'd0;
    localparam ST_LEAD   = 3'd1;
    localparam ST_CS_WAIT= 3'd2;
    localparam ST_XFER   = 3'd3;
    localparam ST_TRAIL  = 3'd4;
    localparam ST_DONE   = 3'd5;

    reg  [2:0]            state;
    reg  [7:0]            hperiod_cnt;
    reg  [7:0]            cs_wait_cnt;   // CS_WAIT delay counter
    reg  [5:0]            edge_cnt;
    reg  [DATA_WIDTH-1:0] tx_shift;
    reg  [DATA_WIDTH-1:0] rx_shift;
    reg                   sclk_int;

    wire is_sample, is_shift;
    assign is_sample = (cpha == 1'b0) ? ~edge_cnt[0] : edge_cnt[0];
    assign is_shift  = ~is_sample;

    // Total SCLK edges: 2*DW for CPHA=0, 2*DW-1 for CPHA=1
    wire [5:0] xfer_edges;
    assign xfer_edges = (cpha == 1'b0) ? (data_width << 1)
                                       : (data_width << 1) - 6'd1;

    // CS_WAIT: need at least 5 cycles for slave to respond (2 sync + 1 output + margin)
    // But also at least clk_div for consistent SCLK timing
    wire [7:0] cs_wait_end;
    assign cs_wait_end = (clk_div > 8'd5) ? (clk_div - 8'd1) : 8'd4;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state      <= ST_IDLE;
            hperiod_cnt<= 8'd0;
            cs_wait_cnt<= 8'd0;
            edge_cnt   <= 6'd0;
            sclk_int   <= 1'b0;
            cs_n       <= 1'b1;
            busy       <= 1'b0;
            done       <= 1'b0;
            rx_valid   <= 1'b0;
            sclk       <= 1'b0;
            mosi       <= 1'b0;
            tx_shift   <= {DATA_WIDTH{1'b0}};
            rx_shift   <= {DATA_WIDTH{1'b0}};
            rx_data    <= {DATA_WIDTH{1'b0}};
        end else begin
            done     <= 1'b0;
            rx_valid <= 1'b0;

            //=========================================================
            // Half-period counter (LEAD, XFER, TRAIL)
            //=========================================================
            if (state == ST_LEAD || state == ST_XFER || state == ST_TRAIL) begin
                if (hperiod_cnt >= clk_div - 1)
                    hperiod_cnt <= 8'd0;
                else
                    hperiod_cnt <= hperiod_cnt + 8'd1;
            end else begin
                hperiod_cnt <= 8'd0;
            end

            //=========================================================
            // CS_WAIT delay counter
            //=========================================================
            if (state == ST_CS_WAIT) begin
                cs_wait_cnt <= cs_wait_cnt + 8'd1;
            end else begin
                cs_wait_cnt <= 8'd0;
            end

            //=========================================================
            // State machine
            //=========================================================
            case (state)

                ST_IDLE: begin
                    cs_n     <= 1'b1;
                    busy     <= 1'b0;
                    sclk_int <= cpol;
                    sclk     <= cpol;
                    mosi     <= 1'b0;
                    edge_cnt <= 6'd0;

                    if (start) begin
                        tx_shift <= tx_data;
                        rx_shift <= {DATA_WIDTH{1'b0}};
                        busy     <= 1'b1;
                        cs_n     <= 1'b0;
                        mosi     <= tx_data[DATA_WIDTH-1];

                        if (cpha == 1'b0)
                            state <= ST_LEAD;
                        else
                            state <= ST_CS_WAIT;
                    end
                end

                //=====================================================
                // LEAD: half-period setup for CPHA=0
                //=====================================================
                ST_LEAD: begin
                    if (hperiod_cnt == clk_div - 1)
                        state <= ST_XFER;
                end

                //=====================================================
                // CS_WAIT: wait for slave to drive MISO, then capture MSB
                // Slave needs ~3-4 cycles: 2-cycle sync + 1 cycle output
                //=====================================================
                ST_CS_WAIT: begin
                    // Capture MISO after ~5 cycles for slave to respond
                    // Slave: 2-cycle CS sync + 1-cycle output + margin
                    if (cs_wait_cnt == 8'd4) begin
                        rx_shift <= {{(DATA_WIDTH-1){1'b0}}, miso};
                    end
                    // Enter XFER; wait is max(clk_div-1, 4) cycles
                    if (cs_wait_cnt == cs_wait_end) begin
                        state <= ST_XFER;
                    end
                end

                //=====================================================
                // XFER: generate SCLK, sample & shift
                //=====================================================
                ST_XFER: begin
                    if (hperiod_cnt == clk_div - 1) begin
                        if (edge_cnt == xfer_edges) begin
                            if (cpha == 1'b0)
                                state <= ST_TRAIL;
                            else
                                state <= ST_DONE;
                        end else begin
                            sclk_int <= ~sclk_int;
                            sclk     <= ~sclk_int;
                            edge_cnt <= edge_cnt + 6'd1;

                            if (is_sample) begin
                                rx_shift <= {rx_shift[DATA_WIDTH-2:0], miso};
                            end

                            if (is_shift) begin
                                tx_shift <= {tx_shift[DATA_WIDTH-2:0], 1'b0};
                                mosi     <= tx_shift[DATA_WIDTH-2];
                            end
                        end
                    end
                end

                //=====================================================
                // TRAIL: half-period trailing for CPHA=0
                //=====================================================
                ST_TRAIL: begin
                    if (hperiod_cnt == clk_div - 1)
                        state <= ST_DONE;
                end

                //=====================================================
                // DONE
                //=====================================================
                ST_DONE: begin
                    cs_n     <= 1'b1;
                    busy     <= 1'b0;
                    sclk_int <= cpol;
                    sclk     <= cpol;
                    mosi     <= 1'b0;
                    done     <= 1'b1;
                    rx_data  <= rx_shift;
                    rx_valid <= 1'b1;
                    state    <= ST_IDLE;
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule
