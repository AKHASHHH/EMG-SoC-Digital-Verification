
`timescale 1ns/1ps

`include "uvm_macros.svh"
import uvm_pkg::*;

class emg_uvm_smoke_test extends uvm_test;

    `uvm_component_utils(emg_uvm_smoke_test)

    function new(string name = "emg_uvm_smoke_test",
                 uvm_component parent = null);
        super.new(name, parent);
    endfunction

    virtual task run_phase(uvm_phase phase);
        phase.raise_objection(this);

        `uvm_info("EMG_UVM",
                  "UVM environment initialized successfully",
                  UVM_LOW)

        `uvm_info("EMG_UVM",
                  "Ready to develop ADC serial agent",
                  UVM_LOW)

        #100;

        phase.drop_objection(this);
    endtask

endclass

module tb_emg_uvm_smoke;

    initial begin
        run_test("emg_uvm_smoke_test");
    end

endmodule

