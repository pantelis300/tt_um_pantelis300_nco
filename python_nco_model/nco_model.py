#!/usr/bin/env python3
"""
Bit-accurate Python model of a quarter-wave NCO with linear interpolation.

Architecture:
- 16-bit phase accumulator
- Upper 8 bits: integer phase index (0..255)
- Lower 8 bits: fractional phase for interpolation
- 64-entry quarter-wave ROM: base[n] = round(127 * sin(2*pi*n/256)), n=0..63
- Full 8-bit sine (0..255, midscale 128) reconstructed via symmetry
- Linear interpolation between consecutive samples

Frequency mapping (with PHASE_WIDTH=16):
    phase_inc = freq_ctrl
    f_out = (freq_ctrl / 2^16) * f_clk
"""

import math
import matplotlib.pyplot as plt

# ----------------- NCO / ROM parameters -------------------------------------
PHASE_WIDTH   = 16
INT_BITS      = 8                    # integer index bits (0..255)
FRAC_BITS     = PHASE_WIDTH - INT_BITS
AMP_BITS      = 8                    # output amplitude bits
PHASE_MASK    = (1 << PHASE_WIDTH) - 1

ROM_ADDR_BITS = 6                    # 64-entry quarter-wave ROM
ROM_DEPTH     = 1 << ROM_ADDR_BITS


def to_signed(val: int, bits: int) -> int:
    """Interpret val as signed two's complement with given bit width."""
    mask = (1 << bits) - 1
    val &= mask
    if val & (1 << (bits - 1)):
        return val - (1 << bits)
    return val


def generate_quarter_sine_rom():
    """
    Generate 64-entry quarter-wave ROM (0..pi/2) with amplitudes 0..127:
        base[n] = round(127 * sin(2*pi*n/256)), n = 0..63
    """
    rom = []
    for n in range(ROM_DEPTH):
        amp = int(round(127 * math.sin(2.0 * math.pi * n / 256.0)))
        # amp is mathematically in 0..127 already, but clamp for safety
        amp = max(0, min(127, amp))
        rom.append(amp)
    return rom


class NCOQuarterModel:
    """
    Quarter-wave NCO with fixed-point interpolation, matching the Verilog design.
    """

    def __init__(self, rom):
        self.rom = rom
        self.phase_width = PHASE_WIDTH
        self.frac_bits   = FRAC_BITS
        self.int_bits    = INT_BITS
        self.phase_mask  = PHASE_MASK
        self.phase_acc   = 0

    def reset(self):
        self.phase_acc = 0

    # -------- quarter-wave reconstruction: 8-bit full sine from ROM ----------
    def full_sine_from_quarter(self, idx: int) -> int:
        """
        Map 8-bit index 0..255 to full 8-bit sine sample (0..255, midscale 128)
        using a 64-entry quarter-wave ROM holding 0..127 amplitudes.

        Quadrants:
            0: 0 .. pi/2
            1: pi/2 .. pi
            2: pi .. 3pi/2
            3: 3pi/2 .. 2pi
        """
        idx  &= 0xFF
        quad = (idx >> 6) & 0x3     # upper 2 bits
        qidx = idx & 0x3F           # lower 6 bits

        if quad == 0:
            addr = qidx
            base = self.rom[addr]
            val  = 128 + base
        elif quad == 1:
            addr = 63 - qidx
            base = self.rom[addr]
            val  = 128 + base
        elif quad == 2:
            addr = qidx
            base = self.rom[addr]
            val  = 128 - base
        else:  # quad == 3
            addr = 63 - qidx
            base = self.rom[addr]
            val  = 128 - base

        return val & 0xFF

    # -------------------------- one NCO step ---------------------------------
    def step(self, freq_ctrl: int) -> int:
        """
        Generate one output sample and update phase accumulator.

        Fixed-point details (matching RTL):

            phase_inc = zero_extend(freq_ctrl) (16-bit; freq_ctrl in LSBs)
            phase_acc = (phase_acc + phase_inc) mod 2^16

            idx0 = phase_acc[15:8]
            idx1 = idx0 + 1
            frac = phase_acc[7:0]

            y0 = full_sine(idx0)
            y1 = full_sine(idx1)

            diff = (y1 - y0) as signed 9-bit
            mult = diff * frac as signed 17-bit
            scaled_diff = mult >>> 8   (arithmetic shift)
            y = y0 + scaled_diff as 9-bit signed
            sample = y[7:0]
        """
        # Put freq_ctrl in the LSBs so fractional phase moves too
        phase_inc = freq_ctrl & 0xFF

        phase = self.phase_acc

        # Integer and fractional parts
        idx0 = (phase >> self.frac_bits) & 0xFF
        idx1 = (idx0 + 1) & 0xFF
        frac = phase & ((1 << self.frac_bits) - 1)

        # Reconstruct full-wave samples
        y0 = self.full_sine_from_quarter(idx0)
        y1 = self.full_sine_from_quarter(idx1)

        # 9-bit signed diff
        diff_raw = (y1 - y0) & ((1 << (AMP_BITS + 1)) - 1)
        diff     = to_signed(diff_raw, AMP_BITS + 1)

        # frac as 9-bit non-negative
        frac9 = frac & ((1 << (FRAC_BITS + 1)) - 1)

        # 17-bit signed product
        mult_raw = (diff * frac9) & ((1 << (AMP_BITS + FRAC_BITS + 1)) - 1)
        mult     = to_signed(mult_raw, AMP_BITS + FRAC_BITS + 1)

        # arithmetic right shift by FRAC_BITS
        scaled_diff = mult >> FRAC_BITS
        scaled_raw  = scaled_diff & ((1 << (AMP_BITS + 1)) - 1)
        scaled9     = to_signed(scaled_raw, AMP_BITS + 1)

        # y0 extended to 9-bit signed (non-negative)
        y0_ext_raw = y0 & ((1 << (AMP_BITS + 1)) - 1)
        y0_ext     = to_signed(y0_ext_raw, AMP_BITS + 1)

        # 9-bit signed sum, wrap-around
        sum_raw = (y0_ext + scaled9) & ((1 << (AMP_BITS + 1)) - 1)
        sample  = sum_raw & ((1 << AMP_BITS) - 1)

        # Update phase accumulator
        self.phase_acc = (self.phase_acc + phase_inc) & self.phase_mask

        return sample

    # -------------------------- multi-step run -------------------------------
    def run(self, freq_ctrl: int, num_samples: int):
        self.reset()
        return [self.step(freq_ctrl) for _ in range(num_samples)]


def main():
    # Build ROM and NCO
    rom = generate_quarter_sine_rom()
    nco = NCOQuarterModel(rom)

    # Frequencies to visualize (extremes + middle)
    freq_list   = [0, 1, 64, 128, 192, 255]
    num_samples = 512

    results = {f: nco.run(f, num_samples) for f in freq_list}

    # Dump a reference file for freq_ctrl = 128 (for RTL comparison)
    ref_freq = 128
    ref_name = "nco_qwave_python_out_freq128.txt"
    with open(ref_name, "w") as f:
        for i, v in enumerate(results[ref_freq]):
            f.write(f"{i} {v}\n")
    print(f"Wrote {ref_name} with {num_samples} samples")

    # Plot each frequency in its own subplot
    fig, axes = plt.subplots(len(freq_list), 1, sharex=True, figsize=(10, 12))
    for ax, f in zip(axes, freq_list):
        ax.plot(range(num_samples), results[f])
        ax.set_ylabel(f"f_ctrl={f}")
        ax.grid(True)

    axes[-1].set_xlabel("Sample index")
    fig.suptitle("Quarter-wave NCO outputs for various freq_ctrl values")
    fig.tight_layout(rect=[0, 0.03, 1, 0.95])
    fig.savefig("nco_qwave_waveforms.png")
    print("Saved plot to nco_qwave_waveforms.png")


if __name__ == "__main__":
    main()

