
`timescale 1ns/1ps

interface adc_uvm_if(input logic clk);
    logic rst_n = 0;
    logic sdo = 0;
    logic fs = 0;
    logic [9:0] sample_data;
    logic sample_channel;
    logic sample_valid;
endinterface

`include "uvm_macros.svh"
import uvm_pkg::*;

// One transaction represents one complete ADC frame.
class adc_item extends uvm_sequence_item;
    rand bit channel;
    rand bit [9:0] sample;

    `uvm_object_utils(adc_item)

    function new(string name="adc_item");
        super.new(name);
    endfunction
endclass

class adc_sequence extends uvm_sequence #(adc_item);
    `uvm_object_utils(adc_sequence)

    function new(string name="adc_sequence");
        super.new(name);
    endfunction

    task body();
        adc_item tr;
        for (int i=0; i<200; i++) begin
            tr = adc_item::type_id::create("tr");
            start_item(tr);
            if (!tr.randomize())
                `uvm_fatal("RAND", "Randomization failed")

            tr.channel = (i % 2);
            // Include important ADC boundary cases.
            case (i)
                0: tr.sample = 0;
                1: tr.sample = 1023;
                2: tr.sample = 512;
                3: tr.sample = 584;
                4: tr.sample = 405;
                default: ;
            endcase
            finish_item(tr);
        end
    endtask
endclass

class adc_sequencer extends uvm_sequencer #(adc_item);
    `uvm_component_utils(adc_sequencer)

    function new(string name, uvm_component parent);
        super.new(name,parent);
    endfunction
endclass

class adc_driver extends uvm_driver #(adc_item);
    `uvm_component_utils(adc_driver)
    virtual adc_uvm_if vif;

    function new(string name, uvm_component parent);
        super.new(name,parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual adc_uvm_if)::
              get(this,"","vif",vif))
            `uvm_fatal("VIF","Driver interface missing")
    endfunction

    task send_bit(bit value, bit start_frame);
        @(posedge vif.clk);
        #1;
        vif.sdo = value;
        vif.fs = start_frame;
        @(negedge vif.clk);
        #2;
    endtask

    task run_phase(uvm_phase phase);
        adc_item tr;
        wait(vif.rst_n === 1'b1);

        forever begin
            seq_item_port.get_next_item(tr);

            send_bit(tr.channel, 1'b1);
            for (int k=9; k>=0; k--)
                send_bit(tr.sample[k], 1'b0);
            repeat (5)
                send_bit(0, 0);

            seq_item_port.item_done();
        end
    endtask
endclass

class adc_observation extends uvm_sequence_item;
    bit channel;
    bit [9:0] sample;
    logic actual_valid;
    logic actual_channel;
    logic [9:0] actual_data;

    `uvm_object_utils(adc_observation)

    function new(string name="adc_observation");
        super.new(name);
    endfunction
endclass

class adc_monitor extends uvm_monitor;
    `uvm_component_utils(adc_monitor)
    virtual adc_uvm_if vif;
    uvm_analysis_port #(adc_observation) ap;

    function new(string name, uvm_component parent);
        super.new(name,parent);
        ap = new("ap",this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual adc_uvm_if)::
              get(this,"","vif",vif))
            `uvm_fatal("VIF","Monitor interface missing")
    endfunction

    task run_phase(uvm_phase phase);
        bit active = 0;
        bit ch;
        bit [9:0] shifted;
        int count = 0;
        adc_observation obs;

        forever begin
            @(negedge vif.clk);
            #1; // Observe after receiver nonblocking updates.

            if (!vif.rst_n) begin
                active = 0;
                count = 0;
            end
            else if (vif.fs) begin
                ch = vif.sdo;
                shifted = 0;
                count = 0;
                active = 1;
            end
            else if (active) begin
                shifted = {shifted[8:0],vif.sdo};
                count++;

                if (count == 10) begin
                    obs = adc_observation::type_id::
                          create("obs");
                    obs.channel = ch;
                    obs.sample = shifted;
                    obs.actual_valid = vif.sample_valid;
                    obs.actual_channel = vif.sample_channel;
                    obs.actual_data = vif.sample_data;
                    ap.write(obs);
                    active = 0;
                end
            end
        end
    endtask
endclass

class adc_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(adc_scoreboard)
    uvm_analysis_imp #(adc_observation,adc_scoreboard) imp;

    int passed = 0;
    int failed = 0;

    function new(string name, uvm_component parent);
        super.new(name,parent);
        imp = new("imp",this);
    endfunction

    function void write(adc_observation obs);
        if (obs.actual_valid === 1'b1 &&
            obs.actual_channel === obs.channel &&
            obs.actual_data === obs.sample) begin
            passed++;
        end
        else begin
            failed++;
            `uvm_error("ADC_MISMATCH",
                $sformatf(
                  "Expected CH=%0d DATA=%0d; got VALID=%b CH=%0d DATA=%0d",
                  obs.channel,obs.sample,
                  obs.actual_valid,obs.actual_channel,
                  obs.actual_data))
        end
    endfunction

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        if (passed == 200 && failed == 0)
            `uvm_info("ADC_UVM_PASS",
                      "200/200 ADC frames correctly decoded",
                      UVM_NONE)
        else
            `uvm_error("ADC_UVM_FAIL",
                       $sformatf("Passed=%0d Failed=%0d",
                                 passed,failed))
    endfunction
endclass

class adc_agent extends uvm_agent;
    `uvm_component_utils(adc_agent)
    adc_sequencer sqr;
    adc_driver drv;
    adc_monitor mon;

    function new(string name,uvm_component parent);
        super.new(name,parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr=adc_sequencer::type_id::create("sqr",this);
        drv=adc_driver::type_id::create("drv",this);
        mon=adc_monitor::type_id::create("mon",this);
    endfunction

    function void connect_phase(uvm_phase phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction
endclass

class adc_env extends uvm_env;
    `uvm_component_utils(adc_env)
    adc_agent agent;
    adc_scoreboard sb;

    function new(string name,uvm_component parent);
        super.new(name,parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        agent=adc_agent::type_id::create("agent",this);
        sb=adc_scoreboard::type_id::create("sb",this);
    endfunction

    function void connect_phase(uvm_phase phase);
        agent.mon.ap.connect(sb.imp);
    endfunction
endclass

class adc_uvm_test extends uvm_test;
    `uvm_component_utils(adc_uvm_test)
    adc_env env;

    function new(string name,uvm_component parent);
        super.new(name,parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        env=adc_env::type_id::create("env",this);
    endfunction

    task run_phase(uvm_phase phase);
        adc_sequence seq;
        phase.raise_objection(this);

        seq=adc_sequence::type_id::create("seq");
        seq.start(env.agent.sqr);
        repeat (4) @(posedge env.agent.drv.vif.clk);

        phase.drop_objection(this);
    endtask
endclass

module tb_adc_uvm;
    logic clk=0;
    always #7812.5 clk=~clk;

    adc_uvm_if bus(clk);

    adc_serial_receiver dut(
        .clk(clk),
        .rst_n(bus.rst_n),
        .sdo(bus.sdo),
        .fs(bus.fs),
        .sample_data(bus.sample_data),
        .sample_channel(bus.sample_channel),
        .sample_valid(bus.sample_valid)
    );

    initial begin
        repeat (5) @(negedge clk);
        bus.rst_n=1;
    end

    initial begin
        uvm_config_db#(virtual adc_uvm_if)::
            set(null,"*","vif",bus);
        run_test("adc_uvm_test");
    end
endmodule

