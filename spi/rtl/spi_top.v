//=============================================================================
// SPI Top-Level Wrapper — Master + Slave connected via SPI bus
//=============================================================================
// This wrapper is used for synthesis to produce a complete SPI system.
// For gate-level simulation, this wrapper is synthesized and the testbench
// instantiates the synthesized version.
//=============================================================================

module spi_top #(
    parameter DATA_WIDTH = 8,
    parameter CLK_DIV    = 10
) (
    input  wire                     clk,
    input  wire                     rst_n,

    // --- Master control ---
    input  wire                     m_start,
    input  wire                     m_cpol,
    input  wire                     m_cpha,
    input  wire [4:0]               m_data_width,
    input  wire [7:0]               m_clk_div,
    input  wire [DATA_WIDTH-1:0]    m_tx_data,
    output wire [DATA_WIDTH-1:0]    m_rx_data,
    output wire                     m_rx_valid,
    output wire                     m_busy,
    output wire                     m_done,

    // --- Slave control ---
    input  wire [DATA_WIDTH-1:0]    s_tx_data,
    output wire [DATA_WIDTH-1:0]    s_rx_data,
    output wire                     s_rx_valid,
    output wire                     s_transfer_active,

    // --- SPI bus (external visibility for debug) ---
    output wire                     sclk,
    output wire                     mosi,
    output wire                     miso,
    output wire                     cs_n
);

    spi_master #(
        .DATA_WIDTH(DATA_WIDTH),
        .CLK_DIV   (CLK_DIV)
    ) u_master (
        .clk        (clk),
        .rst_n      (rst_n),
        .start      (m_start),
        .cpol       (m_cpol),
        .cpha       (m_cpha),
        .data_width (m_data_width),
        .clk_div    (m_clk_div),
        .tx_data    (m_tx_data),
        .rx_data    (m_rx_data),
        .rx_valid   (m_rx_valid),
        .sclk       (sclk),
        .mosi       (mosi),
        .miso       (miso),
        .cs_n       (cs_n),
        .busy       (m_busy),
        .done       (m_done)
    );

    spi_slave #(
        .DATA_WIDTH(DATA_WIDTH)
    ) u_slave (
        .sclk            (sclk),
        .mosi            (mosi),
        .cs_n            (cs_n),
        .cpol            (m_cpol),
        .cpha            (m_cpha),
        .data_width      (m_data_width),
        .clk             (clk),
        .rst_n           (rst_n),
        .tx_data         (s_tx_data),
        .rx_data         (s_rx_data),
        .rx_valid        (s_rx_valid),
        .miso            (miso),
        .transfer_active (s_transfer_active)
    );

endmodule
