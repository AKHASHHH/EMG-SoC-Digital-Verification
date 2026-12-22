
`timescale 1ns/1ps

`include "uvm_macros.svh"
import uvm_pkg::*;

// ============================================================
// INTERFACE
// ============================================================

interface emg_uvm_if(input logic clk);

    logic rst_n = 0;
    logic sdo = 0;
    logic fs = 0;

    logic [9:0] adc_data;
    logic adc_channel;
    logic adc_valid;

    logic [1:0] command;
    logic decision_valid;
    logic [9:0] target_pos;
    logic [9:0] pos_fb;

    logic pwm_out;
    logic motor_dir;
    logic safe_stop;
    logic wdt_fault;
    logic limit_fault;

endinterface


// ============================================================
// TRANSACTION
// ============================================================

class emg_adc_item extends uvm_sequence_item;

    rand bit channel;
    rand bit [9:0] sample;

    `uvm_object_utils(emg_adc_item)

    function new(string name="emg_adc_item");
        super.new(name);
    endfunction

endclass


// ============================================================
// SEQUENCER
// ============================================================

class emg_adc_sequencer extends uvm_sequencer #(emg_adc_item);

    `uvm_component_utils(emg_adc_sequencer)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

endclass


// ============================================================
// DIRECTED FLEX SEQUENCE
// 900 channel pairs = 1800 serial ADC frames
// ============================================================

class emg_flex_sequence extends uvm_sequence #(emg_adc_item);

    `uvm_object_utils(emg_flex_sequence)

    function new(string name="emg_flex_sequence");
        super.new(name);
    endfunction

    task body();

        emg_adc_item tr;
        int sample_a;

        for (int n = 0; n < 900; n++) begin

            // Channel A: active muscle
            sample_a = (n % 2 == 0) ? 762 : 262;

            tr = emg_adc_item::type_id::create("frame_a");

            start_item(tr);
            tr.channel = 1'b0;
            tr.sample = sample_a[9:0];
            finish_item(tr);

            // Channel B: inactive muscle
            tr = emg_adc_item::type_id::create("frame_b");

            start_item(tr);
            tr.channel = 1'b1;
            tr.sample = 10'd512;
            finish_item(tr);

        end

    endtask

endclass


// ============================================================
// DRIVER
// Sends channel bit + 10 data bits + 5 idle bits
// ============================================================

class emg_adc_driver extends uvm_driver #(emg_adc_item);

    `uvm_component_utils(emg_adc_driver)

    virtual emg_uvm_if vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);

        super.build_phase(phase);

        if (!uvm_config_db#(virtual emg_uvm_if)::
              get(this, "", "vif", vif))
            `uvm_fatal("VIF", "Driver interface missing")

    endfunction

    task send_bit(bit value, bit frame_start);

        @(posedge vif.clk);
        #1;

        vif.sdo = value;
        vif.fs = frame_start;

        @(negedge vif.clk);
        #2;

    endtask

    task run_phase(uvm_phase phase);

        emg_adc_item tr;

        wait(vif.rst_n === 1'b1);

        forever begin

            seq_item_port.get_next_item(tr);

            // Channel identification bit
            send_bit(tr.channel, 1'b1);

            // 10-bit sample, MSB first
            for (int k = 9; k >= 0; k--)
                send_bit(tr.sample[k], 1'b0);

            // Five idle clocks
            repeat (5)
                send_bit(1'b0, 1'b0);

            seq_item_port.item_done();

        end

    endtask

endclass


// ============================================================
// MONITOR TRANSACTION
// ============================================================

class emg_adc_observation extends uvm_sequence_item;

    bit channel;
    bit [9:0] sample;

    logic actual_valid;
    logic actual_channel;
    logic [9:0] actual_data;

    `uvm_object_utils(emg_adc_observation)

    function new(string name="emg_adc_observation");
        super.new(name);
    endfunction

endclass


// ============================================================
// PASSIVE ADC MONITOR
// Reconstructs serial data and compares receiver output
// ============================================================

class emg_adc_monitor extends uvm_monitor;

    `uvm_component_utils(emg_adc_monitor)

    virtual emg_uvm_if vif;

    uvm_analysis_port #(emg_adc_observation) ap;

    function new(string name, uvm_component parent);

        super.new(name, parent);
        ap = new("ap", this);

    endfunction

    function void build_phase(uvm_phase phase);

        super.build_phase(phase);

        if (!uvm_config_db#(virtual emg_uvm_if)::
              get(this, "", "vif", vif))
            `uvm_fatal("VIF", "Monitor interface missing")

    endfunction

    task run_phase(uvm_phase phase);

        bit active = 0;
        bit channel;
        bit [9:0] shifted;

        int count = 0;

        emg_adc_observation obs;

        forever begin

            @(negedge vif.clk);
            #1;

            if (!vif.rst_n) begin

                active = 0;
                count = 0;

            end
            else if (vif.fs) begin

                channel = vif.sdo;
                shifted = 0;
                count = 0;
                active = 1;

            end
            else if (active) begin

                shifted = {shifted[8:0], vif.sdo};
                count++;

                if (count == 10) begin

                    obs = emg_adc_observation::type_id::
                          create("obs");

                    obs.channel = channel;
                    obs.sample = shifted;

                    obs.actual_valid = vif.adc_valid;
                    obs.actual_channel = vif.adc_channel;
                    obs.actual_data = vif.adc_data;

                    ap.write(obs);

                    active = 0;

                end

            end

        end

    endtask

endclass


// ============================================================
// SCOREBOARD
// ============================================================

class emg_adc_scoreboard extends uvm_scoreboard;

    `uvm_component_utils(emg_adc_scoreboard)

    uvm_analysis_imp #(emg_adc_observation,
                       emg_adc_scoreboard) imp;

    int passed = 0;
    int failed = 0;

    int expected_frames = 1800;

    function new(string name, uvm_component parent);

        super.new(name, parent);
        imp = new("imp", this);

    endfunction

    function void write(emg_adc_observation obs);

        if (obs.actual_valid === 1'b1 &&
            obs.actual_channel === obs.channel &&
            obs.actual_data === obs.sample) begin

            passed++;

        end
        else begin

            failed++;

            `uvm_error("ADC_MISMATCH",
                $sformatf(
                    "Expected channel=%0d sample=%0d; actual valid=%b channel=%0d sample=%0d",
                    obs.channel,
                    obs.sample,
                    obs.actual_valid,
                    obs.actual_channel,
                    obs.actual_data))

        end

    endfunction

    function void report_phase(uvm_phase phase);

        super.report_phase(phase);

        if (passed == expected_frames && failed == 0) begin

            `uvm_info("ADC_UVM_PASS",
                $sformatf(
                    "%0d/%0d ADC frames correctly decoded",
                    passed, expected_frames),
                UVM_NONE)

        end
        else begin

            `uvm_error("ADC_UVM_FAIL",
                $sformatf(
                    "Expected=%0d Passed=%0d Failed=%0d",
                    expected_frames, passed, failed))

        end

    endfunction

endclass


// ============================================================
// UVM AGENT
// ============================================================

class emg_adc_agent extends uvm_agent;

    `uvm_component_utils(emg_adc_agent)

    emg_adc_sequencer sqr;
    emg_adc_driver drv;
    emg_adc_monitor mon;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);

        super.build_phase(phase);

        sqr = emg_adc_sequencer::type_id::create("sqr", this);
        drv = emg_adc_driver::type_id::create("drv", this);
        mon = emg_adc_monitor::type_id::create("mon", this);

    endfunction

    function void connect_phase(uvm_phase phase);

        super.connect_phase(phase);

        drv.seq_item_port.connect(sqr.seq_item_export);

    endfunction

endclass


// ============================================================
// UVM ENVIRONMENT
// ============================================================

class emg_uvm_env extends uvm_env;

    `uvm_component_utils(emg_uvm_env)

    emg_adc_agent agent;
    emg_adc_scoreboard sb;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);

        super.build_phase(phase);

        agent = emg_adc_agent::type_id::create("agent", this);
        sb = emg_adc_scoreboard::type_id::create("sb", this);

    endfunction

    function void connect_phase(uvm_phase phase);

        super.connect_phase(phase);

        agent.mon.ap.connect(sb.imp);

    endfunction

endclass


// ============================================================
// FULL DIGITAL UVM FLEX TEST
// ============================================================

class emg_full_uvm_test extends uvm_test;

    `uvm_component_utils(emg_full_uvm_test)

    emg_uvm_env env;

    virtual emg_uvm_if vif;

    int decisions = 0;
    int checks = 0;

    function new(string name="emg_full_uvm_test",
                 uvm_component parent=null);

        super.new(name, parent);

    endfunction

    function void build_phase(uvm_phase phase);

        super.build_phase(phase);

        env = emg_uvm_env::type_id::create("env", this);

        if (!uvm_config_db#(virtual emg_uvm_if)::
              get(this, "", "vif", vif))
            `uvm_fatal("VIF", "Test interface missing")

    endfunction

    // Observe paired EMG decisions throughout the test.
    task count_decisions();

        forever begin
            @(posedge vif.clk);

            if (!vif.rst_n)
                decisions = 0;
            else if (vif.decision_valid)
                decisions++;

        end

    endtask

    task run_phase(uvm_phase phase);

        emg_flex_sequence seq;

        phase.raise_objection(this);

        fork
            count_decisions();
        join_none

        seq = emg_flex_sequence::type_id::create("seq");

        seq.start(env.agent.sqr);

        // Allow final registered updates to settle.
        repeat (8) @(posedge vif.clk);
        #1;

        // Check ADC frames.
        if (env.sb.passed != 1800 ||
            env.sb.failed != 0)
            `uvm_error("ADC_CHECK",
                $sformatf(
                    "ADC passed=%0d failed=%0d",
                    env.sb.passed, env.sb.failed))
        else
            checks++;

        // Check paired-channel decisions.
        if (decisions != 900)
            `uvm_error("DECISIONS",
                $sformatf(
                    "Expected 900 decisions, got %0d",
                    decisions))
        else
            checks++;

        // Check classified movement.
        if (vif.command !== 2'b01)
            `uvm_error("FLEX_CMD", "Expected FLEX command")
        else
            checks++;

        // Check selected target.
        if (vif.target_pos !== 10'd768)
            `uvm_error("FLEX_TARGET", "Expected target 768")
        else
            checks++;

        // Check final motor position within 1% full scale.
        if (vif.pos_fb < 10'd758 ||
            vif.pos_fb > 10'd778)
            `uvm_error("FLEX_TRACK",
                $sformatf(
                    "Motor failed to converge: pos=%0d target=768",
                    vif.pos_fb))
        else
            checks++;

        // Check safety.
        if (vif.safe_stop !== 1'b0 ||
            vif.wdt_fault !== 1'b0 ||
            vif.limit_fault !== 1'b0)
            `uvm_error("SAFETY", "Unexpected safety fault")
        else
            checks++;

        `uvm_info("FULL_EMG_UVM",
            $sformatf(
                "ADC=%0d decisions=%0d command=%0d target=%0d pos=%0d checks=%0d/6",
                env.sb.passed,
                decisions,
                vif.command,
                vif.target_pos,
                vif.pos_fb,
                checks),
            UVM_LOW)

        phase.drop_objection(this);

    endtask

endclass


// ============================================================
// TOP-LEVEL TESTBENCH
// ============================================================

module tb_emg_uvm_full;

    logic clk = 0;

    // 64 kHz digital/ADC clock
    always #7812.5 clk = ~clk;

    emg_uvm_if bus(clk);

    logic adc_clk;
    logic pwm_out;
    logic motor_dir;

    logic safe_stop;
    logic wdt_fault;
    logic limit_fault;

    logic [1:0] command;
    logic decision_valid;

    logic [9:0] target_pos;
    logic [9:0] pos_fb;

    // Complete digital RTL
    emg_digital_top dut (

        .clk(clk),
        .rst_n(bus.rst_n),

        .adc_clk(adc_clk),
        .adc_rst_n(),
        .adc_sdo(bus.sdo),
        .adc_fs(bus.fs),

        .notch_en(1'b0),

        .pos_fb(pos_fb),

        .ext_fault(1'b0),
        .fault_clear(1'b0),

        .target_load(1'b0),
        .target_ext(10'd512),

        .pwm_out(pwm_out),
        .motor_dir(motor_dir),

        .safe_stop(safe_stop),
        .wdt_fault(wdt_fault),
        .limit_fault(limit_fault),

        .command(command),
        .decision_valid(decision_valid),
        .target_pos(target_pos)

    );

    // Behavioral motor with real PWM feedback
    motor_joint_model motor (

        .clk(clk),
        .rst_n(bus.rst_n),

        .pwm_in(pwm_out),
        .dir_in(motor_dir),

        .force_pos_en(1'b0),
        .force_pos_val(10'd512),

        .pos_fb(pos_fb)

    );

    // Observe ADC receiver inside integrated pipeline.
    // No forcing or bypassing RTL.
    assign bus.adc_data =
           dut.u_pipeline.adc_data;

    assign bus.adc_channel =
           dut.u_pipeline.adc_ch;

    assign bus.adc_valid =
           dut.u_pipeline.adc_valid;

    // Observe complete system outputs.
    assign bus.command = command;
    assign bus.decision_valid = decision_valid;
    assign bus.target_pos = target_pos;
    assign bus.pos_fb = pos_fb;

    assign bus.pwm_out = pwm_out;
    assign bus.motor_dir = motor_dir;

    assign bus.safe_stop = safe_stop;
    assign bus.wdt_fault = wdt_fault;
    assign bus.limit_fault = limit_fault;

    // Reset held for more than 2 ms.
    initial begin

        repeat (140) @(negedge clk);
        bus.rst_n = 1'b1;

    end

    initial begin

        uvm_config_db#(virtual emg_uvm_if)::
            set(null, "*", "vif", bus);

        run_test("emg_full_uvm_test");

    end

endmodule

