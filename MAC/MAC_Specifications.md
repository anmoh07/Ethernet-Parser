# Ethernet MAC Specifications

## Scope

This is the MAC system in a five-system device. The other systems are the PHY interface, parser, buffering, and host interface. The MAC uses an 8-bit GMII-style boundary at 1 Gb/s, full duplex. Both clocks are nominally 125 MHz, with one byte per 8 ns cycle. RX and TX each use their own clock. `rst_n` is active low. IEEE 802.3 defines the Ethernet behavior at the PHY-facing boundary. The module split and frame-stream handshake are internal design choices.

## Module connections

```text
PHY interface ──► mac_rx ──► Parser
                    ├──► RX crc32 ────────► mac_rx
                    └──► frame_validator ─► mac_rx

Frame source ───► mac_tx ──► PHY interface
                    ├──► TX crc32 ────────► mac_tx
                    └──► interframe_gap ──► mac_tx
```

`mac_top` wraps both paths. It connects `rx_clk` to `mac_rx.clk` and `tx_clk` to `mac_tx.clk`. The RX checksum instance uses the receive clock. The TX checksum and gap instances use the transmit clock. `frame_validator` is combinational.

## Worked frame

All stream values below are hexadecimal bytes, in order of transfer.

| Field | Bytes | Length |
|---|---|---:|
| Preamble | `55 55 55 55 55 55 55` | 7 |
| Start frame delimiter (SFD) | `D5` | 1 |
| Destination MAC address | `02 00 00 00 00 02` | 6 |
| Source MAC address | `02 00 00 00 00 01` | 6 |
| EtherType | `08 00` | 2 |
| Example payload | `00 01 02 ... 2C 2D` | 46 |
| Frame check sequence (FCS) | `76 D9 55 CB` | 4 |

The example has 60 bytes from destination address through payload, 64 bytes including FCS, and 72 bytes including the full preamble and SFD. The payload is sample data for exercising the MAC byte stream.

## mac_top

The top-level wrapper connects the two byte streams and their controls.

| Direction | Signals | Clock |
|---|---|---|
| PHY interface to MAC | `rx_data`, `rx_dv`, `rx_er` | `rx_clk` |
| MAC to parser | `out_data`, `out_valid`, `out_sop`, `out_eop`, `out_error` | `rx_clk` |
| Frame source to MAC | `in_data`, `in_valid`, `in_sop`, `in_eop` | `tx_clk` |
| MAC to frame source | `in_ready` | `tx_clk` |
| MAC to PHY interface | `tx_data`, `tx_en`, `tx_er` | `tx_clk` |

## mac_rx

The receive module accepts one byte per clock with `rx_dv=1`. The PHY interface asserts `rx_er` to signal a receive error. RX accepts the SFD after zero to seven preamble bytes, extracts the frame bytes, verifies the FCS, and reports the verdict.

```text
rx_data     55 ... 55  D5  02 00 ... 2D  76 D9 55 CB   --
rx_dv        1 ...  1   1   1  1 ...  1   1  1  1  1    0
rx_er        0 ...  0   0   0  0 ...  0   0  0  0  0    0

Delayed output for that same frame:
out_data    02  00  ...  2C  2D
out_valid    1   1  ...   1   1
out_sop      1   0  ...   0   0
out_eop      0   0  ...   0   1
out_error    0   0  ...   0   0
```

The output carries the header, payload, and any padding. `out_sop` and `out_eop` mark the first and last valid bytes. A valid EOP with `out_error=0` accepts the frame. A valid EOP with `out_error=1` rejects it. An error pulse without a valid byte aborts any partial frame. Downstream logic holds received bytes provisionally until the final verdict.

## mac_tx

The transmit module takes an outgoing Ethernet header and payload. A byte transfers when `in_valid` and `in_ready` are both high on a rising `tx_clk` edge. `in_sop` and `in_eop` mark the first and last transfers. The source holds the byte and its markers stable while valid and waiting for ready. Once the MAC starts sending frame bytes to the PHY interface, the source supplies bytes through EOP without stalls when TX is ready.

```text
Accepted input:
in_data     02  00  ...  2C  2D
in_sop       1   0  ...   0   0
in_eop       0   0  ...   0   1

PHY-facing output:
tx_data     55 ... 55  D5  02 00 ... 2D  76 D9 55 CB   --
tx_en        1 ...  1   1   1  1 ...  1   1  1  1  1    0
tx_er        0 ...  0   0   0  0 ...  0   0  0  0  0    0
```

TX emits the preamble and SFD, then the header and payload, then any padding and the FCS. For a header and payload shorter than 60 bytes, it adds zero padding before the FCS. `tx_en` stays high from the first preamble byte through the last FCS byte. `tx_er` is low for a clean transmission and signals a transmit error on an aborted transmission.

## crc32

A separate instance serves each direction. The caller pulses `init` before the first byte, then drives `data` with `data_valid=1` for each byte to include. A cycle with both controls low holds the checksum. Each instance processes the destination address through the last payload or padding byte.

The internal register starts at `32'hFFFFFFFF`. It processes each byte least-significant bit first with reflected polynomial `32'hEDB88320`. The output `crc` is the bitwise complement of the internal register. For the example frame, `crc = 32'hCB55D976`. TX appends the low byte first, giving `76 D9 55 CB`. RX compares the computed value against the four received FCS bytes it holds separately.

## frame_validator

RX drives the frame length and the two status inputs. The combinational output reports whether the length is allowed, the FCS matches, and the PHY reported a clean frame.

| Signal | Example | Meaning |
|---|---:|---|
| `frame_len[15:0]` | 64 | Byte count from the first destination byte through the final FCS byte |
| `crc_ok` | 1 | Computed and received FCS match |
| `phy_error_seen` | 0 | No PHY error during the frame |
| `frame_ok` | 1 | Frame passed validation |

## interframe_gap

TX pulses `frame_done` on the final FCS transfer. The next preamble can begin after 12 full idle byte slots, equivalent to 96 bit times. `gap_done` indicates that TX may begin a frame and is also high before the first transmission after reset.

```text
TX byte slot    Last FCS    Idle 1 ... Idle 12    Earliest next preamble
tx_data         CB          --     ... --         55
tx_en            1           0     ...  0          1
frame_done       1           0     ...  0          0
```

## SystemVerilog module declarations

```systemverilog
module mac_top (
    input  logic       rst_n,

    input  logic       rx_clk,
    input  logic [7:0] rx_data,
    input  logic       rx_dv,
    input  logic       rx_er,

    output logic [7:0] out_data,
    output logic       out_valid,
    output logic       out_sop,
    output logic       out_eop,
    output logic       out_error,

    input  logic       tx_clk,
    input  logic [7:0] in_data,
    input  logic       in_valid,
    input  logic       in_sop,
    input  logic       in_eop,
    output logic       in_ready,

    output logic [7:0] tx_data,
    output logic       tx_en,
    output logic       tx_er
);
endmodule

module mac_rx (
    input  logic       clk,
    input  logic       rst_n,

    input  logic [7:0] rx_data,
    input  logic       rx_dv,
    input  logic       rx_er,

    output logic [7:0] out_data,
    output logic       out_valid,
    output logic       out_sop,
    output logic       out_eop,
    output logic       out_error
);
endmodule

module mac_tx (
    input  logic       clk,
    input  logic       rst_n,

    input  logic [7:0] in_data,
    input  logic       in_valid,
    input  logic       in_sop,
    input  logic       in_eop,
    output logic       in_ready,

    output logic [7:0] tx_data,
    output logic       tx_en,
    output logic       tx_er
);
endmodule

module crc32 (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        init,
    input  logic        data_valid,
    input  logic [7:0]  data,
    output logic [31:0] crc
);
endmodule

module frame_validator (
    input  logic [15:0] frame_len,
    input  logic        crc_ok,
    input  logic        phy_error_seen,
    output logic        frame_ok
);
endmodule

module interframe_gap (
    input  logic clk,
    input  logic rst_n,
    input  logic frame_done,
    output logic gap_done
);
endmodule
```

## References

- [IEEE 802.3 Ethernet standard](https://standards.ieee.org/ieee/802/10422/)
- [IEEE 802.3 Clause 35 GMII signal definitions](https://www.onetel.de/wp-content/uploads/2016/11/802.3-2015_SECTION3.pdf#page=24)
- [AMD GMII receive preamble behavior](https://docs.amd.com/r/3.0-English/pg292-ethernet-1-10-25g/GMII-Reception?contentId=AhLUGS9Mmd7fw7_EXUICuA)
