
`timescale 1ns/1ps

// Reuse the already passing UVM agent,
// monitor, scoreboard, and interfaces.
`include "emg_full_uvm_tb.sv"

// ============================================================
// DIRECTED MOVEMENT SEQUENCE
// 0 = REST, 1 = FLEX, 2 = EXTEND
// ============================================================

class emg_movement_sequence extends uvm_sequence #(emg_adc_item);

    `uvm_object_utils(emg_movement_sequence)

    int mode = 0;
    int pairs = 0;

    function new(string name="emg_movement_sequence");
        super.new(name);
    endfunction

    task body();
        emg_adc_item tr;
        bit [9:0] a;
        bit [9:0] b;

        for (int n=0; n<pairs; n++) begin

            a = 10'd512;
            b = 10'd512;

            case (mode)
                1: a = (n % 2 == 0) ? 10'd762 : 10'd262;
                2: b = (n % 2 == 0) ? 10'd762 : 10'd262;
                default: ;
            endcase

            tr = emg_adc_item::type_id::create("frame_a");
            start_item(tr);
            tr.channel = 0;
            tr.sample = a;
            finish_item(tr);

            tr = emg_adc_item::type_id::create("frame_b");
            start_item(tr);
            tr.channel = 1;
            tr.sample = b;
            finish_item(tr);
        end
    endtask
endclass


// ============================================================
// COMPLETE DIGITAL-TOP UVM REGRESSION
// ============================================================

class emg_multi_uvm_test extends uvm_test;

    `uvm_component_utils(emg_multi_uvm_test)

    emg_uvm_env env;
    virtual emg_uvm_if vif;

    int decisions = 0;
    int checks_passed = 0;
    int checks_failed = 0;
    int cumulative_pairs = 0;

    // Coverage for all three movement commands.
    covergroup command_cg with function sample(bit [1:0] cmd);
        option.per_instance = 1;

        movement: coverpoint cmd {
            bins rest   = {2'b00};
            bins flex   = {2'b01};
            bins extend = {2'b10};
            illegal_bins invalid = default;
        }
    endgroup

    function new(string name="emg_multi_uvm_test",
                 uvm_component parent=null);
        super.new(name,parent);
        command_cg = new();
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        env = emg_uvm_env::type_id::create("env",this);

        if (!uvm_config_db#(virtual emg_uvm_if)::
              get(this,"","vif",vif))
            `uvm_fatal("VIF","Interface missing")
    endfunction

    task count_decisions();
        forever begin
            @(posedge vif.clk);
            if (!vif.rst_n)
                decisions = 0;
            else if (vif.decision_valid)
                decisions++;
        end
    endtask

    function void check_result(bit condition, string description);
        if (condition) begin
            checks_passed++;
            `uvm_info("CHECK_PASS",description,UVM_LOW)
        end
        else begin
            checks_failed++;
            `uvm_error("CHECK_FAIL",description)
        end
    endfunction

    task run_stage(int mode,
                   int pairs,
                   bit [1:0] expected_cmd,
                   int expected_target,
                   string stage_name);

        emg_movement_sequence seq;
        int actual_pos;

        seq = emg_movement_sequence::type_id::create("seq");
        seq.mode = mode;
        seq.pairs = pairs;

        `uvm_info("STAGE_START",
            $sformatf("%s: %0d A/B pairs",stage_name,pairs),
            UVM_LOW)

        seq.start(env.agent.sqr);

        repeat (8) @(posedge vif.clk);
        #1;

        cumulative_pairs += pairs;
        actual_pos = int'(vif.pos_fb);

        check_result(
            decisions == cumulative_pairs,
            $sformatf("%s: paired decisions=%0d expected=%0d",
                      stage_name,decisions,cumulative_pairs));

        check_result(
            env.sb.passed == 2*cumulative_pairs &&
            env.sb.failed == 0,
            $sformatf("%s: ADC frames=%0d expected=%0d",
                      stage_name,env.sb.passed,
                      2*cumulative_pairs));

        check_result(
            vif.command === expected_cmd,
            $sformatf("%s: command=%0d expected=%0d",
                      stage_name,vif.command,expected_cmd));

        check_result(
            vif.target_pos === expected_target[9:0],
            $sformatf("%s: target=%0d expected=%0d",
                      stage_name,vif.target_pos,expected_target));

        check_result(
            !$isunknown(vif.pos_fb) &&
            actual_pos >= expected_target-10 &&
            actual_pos <= expected_target+10,
            $sformatf("%s: motor position=%0d target=%0d",
                      stage_name,actual_pos,expected_target));

        check_result(
            vif.safe_stop === 1'b0 &&
            vif.wdt_fault === 1'b0 &&
            vif.limit_fault === 1'b0,
            $sformatf("%s: no unexpected safety fault",
                      stage_name));

        if (vif.command === expected_cmd)
            command_cg.sample(vif.command);

        `uvm_info("STAGE_RESULT",
            $sformatf("%s command=%0d target=%0d actual=%0d decisions=%0d",
                      stage_name,vif.command,vif.target_pos,
                      vif.pos_fb,decisions),UVM_LOW)
    endtask

    task run_phase(uvm_phase phase);

        phase.raise_objection(this);

        env.sb.expected_frames = 6760;

        fork
            count_decisions();
        join_none

        // Total: 3380 paired decisions,
        // 6760 serial ADC frames.

        run_stage(0,180,2'b00,512,"INITIAL_REST");

        run_stage(1,900,2'b01,768,"FLEX");

        run_stage(2,1400,2'b10,256,"EXTEND");

        run_stage(0,900,2'b00,512,"RETURN_REST");

        check_result(
            command_cg.get_inst_coverage() >= 99.9,
            $sformatf("Movement command coverage=%.2f%%",
                      command_cg.get_inst_coverage()));

        `uvm_info("MULTI_UVM_SUMMARY",
            $sformatf(
                "ADC=%0d/6760 decisions=%0d checks=%0d passed, %0d failed, command_coverage=%.2f%%",
                env.sb.passed,decisions,
                checks_passed,checks_failed,
                command_cg.get_inst_coverage()),
            UVM_NONE)

        phase.drop_objection(this);
    endtask
endclass


// ============================================================
// TESTBENCH TOP
// ============================================================

module tb_emg_multi_uvm;

    logic clk = 0;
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

    motor_joint_model motor (
        .clk(clk),
        .rst_n(bus.rst_n),
        .pwm_in(pwm_out),
        .dir_in(motor_dir),
        .force_pos_en(1'b0),
        .force_pos_val(10'd512),
        .pos_fb(pos_fb)
    );

    // Observe integrated receiver without altering RTL.
    assign bus.adc_data = dut.u_pipeline.adc_data;
    assign bus.adc_channel = dut.u_pipeline.adc_ch;
    assign bus.adc_valid = dut.u_pipeline.adc_valid;

    assign bus.command = command;
    assign bus.decision_valid = decision_valid;
    assign bus.target_pos = target_pos;
    assign bus.pos_fb = pos_fb;
    assign bus.pwm_out = pwm_out;
    assign bus.motor_dir = motor_dir;
    assign bus.safe_stop = safe_stop;
    assign bus.wdt_fault = wdt_fault;
    assign bus.limit_fault = limit_fault;

    initial begin
        repeat (140) @(negedge clk);
        bus.rst_n = 1;
    end

    initial begin
        uvm_config_db#(virtual emg_uvm_if)::
            set(null,"*","vif",bus);

        run_test("emg_multi_uvm_test");
    end

endmodule

