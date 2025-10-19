from random import random

import itertools
import logging
import mmap
import os

import cocotb
from cocotb.clock import Clock
from cocotb.queue import Queue
from cocotb.triggers import RisingEdge, FallingEdge, Timer, Event, First
from cocotbext.axi import AxiStreamBus, AxiLiteRam, AxiLiteBus
from cocotbext.pcie.core import RootComplex
from cocotbext.pcie.xilinx.us import UltraScalePlusPcieDevice
from cocotbext.pcie.xilinx.us.interface import RqSource, RcSink, CqSink, CcSource
from cocotbext.pcie.xilinx.us.tlp import Tlp_us
from cocotbext.pcie.core.tlp import TlpType, CplStatus
from cocotbext.pcie.core.utils import PcieId


class PCIeTestBench(object):
    def __init__(self, duv):
        self.duv = duv

        self.log = logging.getLogger("cocotb.tb")
        self.log.setLevel(logging.DEBUG)

        # Create a PCIe Root Complex instance
        self.rc = RootComplex()
        self.clientTag = True

        # Create a simulated Xilinx Integrated Block for PCIe device
        self.dev = UltraScalePlusPcieDevice(
            pcie_generation=3,  # PCIe Gen3
            alignment="dword",  # 32-bit alignment

            # Straddle settings
            cq_straddle=False,
            cc_straddle=False,
            rq_straddle=False,
            rc_straddle=False,
            rc_4tlp_straddle=False,

            # Physical
            pf_count=1,  # Only 1 physical function
            max_payload_size=1024,  # bytes
            enable_client_tag=self.clientTag,
            enable_parity=False,
            enable_rx_msg_interface=False,
            enable_sriov=False,
            enable_extended_configuration=False,

            # MSI
            pf0_msi_enable=True,
            pf0_msi_count=1,
            pf1_msi_enable=False,
            pf1_msi_count=1,
            pf2_msi_enable=False,
            pf2_msi_count=1,
            pf3_msi_enable=False,
            pf3_msi_count=1,

            # MSI-X
            pf0_msix_enable=False,
            pf0_msix_table_size=63,
            pf0_msix_table_bir=4,
            pf0_msix_table_offset=0x00000000,
            pf0_msix_pba_bir=4,
            pf0_msix_pba_offset=0x00000000,
            pf1_msix_enable=False,
            pf1_msix_table_size=63,
            pf1_msix_table_bir=4,
            pf1_msix_table_offset=0x00000000,
            pf1_msix_pba_bir=4,
            pf1_msix_pba_offset=0x00000000,
            pf2_msix_enable=False,
            pf2_msix_table_size=63,
            pf2_msix_table_bir=4,
            pf2_msix_table_offset=0x00000000,
            pf2_msix_pba_bir=4,
            pf2_msix_pba_offset=0x00000000,
            pf3_msix_enable=False,
            pf3_msix_table_size=63,
            pf3_msix_table_bir=4,
            pf3_msix_table_offset=0x00000000,
            pf3_msix_pba_bir=4,
            pf3_msix_pba_offset=0x00000000,

            # Connect signals
            user_clk=duv.clk,
            user_reset=duv.user_reset,

            cq_bus=AxiStreamBus.from_prefix(duv, "s_axis_pcie_cq"),
            cc_bus=AxiStreamBus.from_prefix(duv, "m_axis_pcie_cc"),

            pcie_cq_np_req=duv.pcie_cq_np_req,
            pcie_cq_np_req_count=duv.pcie_cq_np_req_count
        )

        # Base address registers (BARs)
        #  BAR 0
        self.dev.functions[0].configure_bar(0, 16 * 1024 * 1024) # 16 MB

        # Connect root complex to the simulated integrated block device
        self.rc.make_port().connect(self.dev)

        # Connect a AXI-Lite RAM (64 KB) to the DUV
        self.axil_ram = AxiLiteRam(AxiLiteBus.from_prefix(duv, "m_axilite"), duv.clk, duv.user_reset, size=2**16)

        # Monitor error outputs
        # TODO

    def setIdleGenerator(self, idleGenerator=None):
        if idleGenerator:
            self.dev.cq_source.set_pause_generator(idleGenerator)
            self.axil_ram.write_if.b_channel.set_pause_generator(idleGenerator)
            self.axil_ram.read_if.r_channel.set_pause_generator(idleGenerator)

    def setBackpressureGenerator(self, backpressureGenerator=None):
        if backpressureGenerator:
            self.dev.cc_sink.set_pause_generator(backpressureGenerator)
            self.axil_ram.write_if.aw_channel.set_pause_generator(backpressureGenerator)
            self.axil_ram.write_if.w_channel.set_pause_generator(backpressureGenerator)
            self.axil_ram.read_if.ar_channel.set_pause_generator(backpressureGenerator)

@cocotb.test()
async def readWriteMemoryTinyTest(duv, idleGenerator=None, backpressureGenerator=None):
    tb = PCIeTestBench(duv)

    tb.setIdleGenerator(idleGenerator)
    tb.setBackpressureGenerator(backpressureGenerator)

    duv.aresetn.value = 1
    await FallingEdge(duv.user_reset)
    await Timer(100, 'ns')

    await tb.rc.enumerate() # Wait for root complex enumeration

    dev = tb.rc.find_device(tb.dev.functions[0].pcie_id)
    await dev.enable_device()

    tb.log.info("RC detected device: %s", dev.pcie_id)

    dev_bar0 = dev.bar_window[0]

    # Try random tiny write / read (1 byte at a time)
    for _ in range(10):
        length = 1
        pcieOffset = int(random() * (16 * 1024 * 1024 - length))
        tb.log.info(f"Write {length} byte to device BAR0 at offset 0x{pcieOffset:08x}")

        # Prepare sequence data
        data = bytearray([int(random() * 256) for _ in range(length)])

        # Start write
        await dev_bar0.write(pcieOffset, data)

        # Start read
        val = await dev_bar0.read(pcieOffset, length, timeout=10000, timeout_unit='ns')

        # Check data
        assert val == data

    await Timer(1000, 'ns')

    tb.log.debug("Data tiny read/write test done.")

@cocotb.test()
async def readWriteMemoryTest(duv, idleGenerator=None, backpressureGenerator=None):
    tb = PCIeTestBench(duv)

    tb.setIdleGenerator(idleGenerator)
    tb.setBackpressureGenerator(backpressureGenerator)

    duv.aresetn.value = 1
    await FallingEdge(duv.user_reset)
    await Timer(100, 'ns')

    await tb.rc.enumerate() # Wait for root complex enumeration

    dev = tb.rc.find_device(tb.dev.functions[0].pcie_id)
    await dev.enable_device()

    tb.log.info("RC detected device: %s", dev.pcie_id)

    dev_bar0 = dev.bar_window[0]

    # Try random write / read
    for _ in range(10):
        length = int(random() * 1024) + 1
        pcieOffset = int(random() * (16 * 1024 * 1024 - length))
        tb.log.info(f"Write {length} bytes to device BAR0 at offset 0x{pcieOffset:08x}")

        # Prepare sequence data
        data = bytearray([x % 256 for x in range(length)])

        # Start write
        await dev_bar0.write(pcieOffset, data)

        # Start read
        val = await dev_bar0.read(pcieOffset, length, timeout=10000, timeout_unit='ns')

        # Check data
        assert val == data

    await Timer(1000, 'ns')

    tb.log.debug("Data random read/write test done.")

@cocotb.test()
async def readWriteMemoryLongTest(duv, idleGenerator=None, backpressureGenerator=None):
    tb = PCIeTestBench(duv)

    tb.setIdleGenerator(idleGenerator)
    tb.setBackpressureGenerator(backpressureGenerator)

    duv.aresetn.value = 1
    await FallingEdge(duv.user_reset)
    await Timer(100, 'ns')

    await tb.rc.enumerate() # Wait for root complex enumeration

    dev = tb.rc.find_device(tb.dev.functions[0].pcie_id)
    await dev.enable_device()

    tb.log.info("RC detected device: %s", dev.pcie_id)

    dev_bar0 = dev.bar_window[0]

    length = 65536 # 64kB long transfer
    pcieOffset = 0x00000000
    tb.log.info(f"Write {length} bytes to device BAR0 at offset 0x{pcieOffset:08x}")

    # Prepare sequence data
    data = bytearray([x % 256 for x in range(length)])

    # Start write
    await dev_bar0.write(pcieOffset, data)

    # Start read
    val = await dev_bar0.read(pcieOffset, length, timeout=200000, timeout_unit='ns')

    # Check data
    assert val == data

    await Timer(1000, 'ns')
    tb.log.debug("Data long read/write test done.")

