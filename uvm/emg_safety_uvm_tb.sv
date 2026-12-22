
`timescale 1ns/1ps

// Reuses the previously passing ADC agent and scoreboard.
`include "emg_full_uvm_tb.sv"

interface emg_safety_if(input logic clk);
    logic ext_fault = 0;
    logic fault_clear = 0;
    logic force_pos_en = 0;
    logic [9:0] force_pos_val = 512;
endinterface

class emg_safety_sequence extends uvm_sequence #(emg_adc_item);
    `uvm_object_utils(emg_safety_sequence)

    int pairs = 20;

    function new(string name="emg_safety_sequence");
        super.new(name);
    endfunction

    task body();
        emg_adc_item tr;

        for (int n = 0; n < pairs; n++) begin
            tr = emg_adc_item::type_id::create("a_frame");
            start_item(tr);
            tr.channel = 0;
            tr.sample = (n % 2) ? 10'd262 : 10'd762;
            finish_item(tr);

            tr = emg_adc_item::type_id::create("b_frame");
            start_item(tr);
            tr.channel = 1;
            tr.sample = 10'd512;
            finish_item(tr);
        end
    endtask
endclass

class emg_safety_uvm_test extends uvm_test;
    `uvm_component_utils(emg_safety_uvm_test)

    emg_uvm_env env;
    virtual emg_uvm_if vif;
    virtual emg_safety_if safety;

    int passed = 0;
    int failed = 0;

    function new(string name="emg_safety_uvm_test",
                 uvm_component parent=null);
        super.new(name,parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        env = emg_uvm_env::type_id::create("env",this);

        if (!uvm_config_db#(virtual emg_uvm_if)::
              get(this,"","vif",vif))
            `uvm_fatal("VIF","ADC interface missing")

        if (!uvm_config_db#(virtual emg_safety_if)::
              get(this,"","safety",safety))
            `uvm_fatal("VIF","Safety interface missing")
    endfunction

    function void verify_check(bit condition,string description);
        if (condition) begin
            passed++;
            `uvm_info("SAFETY_PASS",description,UVM_LOW)
        end else begin
            failed++;
            `uvm_error("SAFETY_FAIL",description)
        end
    endfunction

    task send_traffic(int pairs);
        emg_safety_sequence seq;
        seq = emg_safety_sequence::type_id::create("seq");
        seq.pairs = pairs;
        seq.start(env.agent.sqr);
    endtask

    task run_phase(uvm_phase phase);
        phase.raise_objection(this);

        // 30 pairs + 12 recovery pairs = 84 ADC frames.
        env.sb.expected_frames = 84;

        // Establish healthy ADC traffic.
        send_traffic(30);
        #1;

        verify_check(env.sb.passed == 60 && env.sb.failed == 0,
              "Initial 60 ADC frames decoded");

        verify_check(vif.safe_stop === 1'b0,
              "Normal traffic does not cause safe stop");

        // -----------------------------------------
        // EXTERNAL FAULT
        // -----------------------------------------
        @(negedge vif.clk);
        #1;
        safety.ext_fault = 1;
        #1;

        verify_check(vif.safe_stop === 1'b1,
              "External fault causes immediate safe stop");

        verify_check(vif.pwm_out === 1'b0,
              "External fault forces PWM low");

        @(posedge vif.clk);
        #1;
        safety.ext_fault = 0;
        #1;

        verify_check(vif.safe_stop === 1'b1,
              "External fault remains latched");

        @(negedge vif.clk);
        safety.fault_clear = 1;

        @(posedge vif.clk);
        #1;

        verify_check(vif.safe_stop === 1'b0,
              "External fault clears after recovery");

        safety.fault_clear = 0;

        // -----------------------------------------
        // WATCHDOG: STOP ADC TRAFFIC
        // -----------------------------------------
        // No new frames are sent. The counter must
        // reach its configured 96-clock timeout.
        repeat (110) @(posedge vif.clk);
        #1;

        verify_check(vif.wdt_fault === 1'b1,
              "Watchdog detects missing ADC decisions");

        verify_check(vif.safe_stop === 1'b1 &&
              vif.pwm_out === 1'b0,
              "Watchdog shuts down motor drive");

        // An attempted clear while watchdog remains
        // active must not release the fault latch.
        @(negedge vif.clk);
        safety.fault_clear = 1;
        @(posedge vif.clk);
        #1;

        verify_check(vif.safe_stop === 1'b1,
              "Watchdog fault cannot clear while active");

        safety.fault_clear = 0;

        // Resume complete channel A/B traffic.
        send_traffic(12);
        #1;

        verify_check(vif.wdt_fault === 1'b0,
              "Watchdog clears when ADC resumes");

        verify_check(vif.safe_stop === 1'b1,
              "Watchdog shutdown remains latched");

        @(negedge vif.clk);
        safety.fault_clear = 1;

        @(posedge vif.clk);
        #1;

        verify_check(vif.safe_stop === 1'b0,
              "Watchdog latch clears after healthy traffic");

        safety.fault_clear = 0;

        // -----------------------------------------
        // HARD POSITION LIMIT
        // -----------------------------------------
        @(negedge vif.clk);
        safety.force_pos_val = 10'd1010;
        safety.force_pos_en = 1;

        @(posedge vif.clk);
        #1;

        verify_check(vif.limit_fault === 1'b1,
              "Out-of-range motor position detected");

        verify_check(vif.safe_stop === 1'b1 &&
              vif.pwm_out === 1'b0,
              "Hard limit shuts down PWM");

        // Try clearing while the position is unsafe.
        @(negedge vif.clk);
        safety.fault_clear = 1;

        @(posedge vif.clk);
        #1;

        verify_check(vif.safe_stop === 1'b1,
              "Hard-limit fault cannot clear while active");

        safety.fault_clear = 0;

        // Return feedback to safe midrange.
        @(negedge vif.clk);
        safety.force_pos_val = 10'd512;

        @(posedge vif.clk);
        #1;

        verify_check(vif.limit_fault === 1'b0,
              "Hard-limit condition removed");

        @(negedge vif.clk);
        safety.force_pos_en = 0;
        safety.fault_clear = 1;

        @(posedge vif.clk);
        #1;

        verify_check(vif.safe_stop === 1'b0,
              "Hard-limit latch clears after recovery");

        safety.fault_clear = 0;

        verify_check(env.sb.passed == 84 && env.sb.failed == 0,
              "All 84 UVM ADC frames decoded");

        `uvm_info("SAFETY_UVM_SUMMARY",
            $sformatf("Safety checks=%0d passed, %0d failed; ADC=%0d/84",
                      passed,failed,env.sb.passed),
            UVM_NONE)

        phase.drop_objection(this);
    endtask

endclass

module tb_emg_safety_uvm;

    logic clk = 0;
    always #7812.5 clk = ~clk;

    emg_uvm_if bus(clk);
    emg_safety_if safety(clk);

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
        .ext_fault(safety.ext_fault),
        .fault_clear(safety.fault_clear),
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
        .force_pos_en(safety.force_pos_en),
        .force_pos_val(safety.force_pos_val),
        .pos_fb(pos_fb)
    );

    assign bus.adc_data =
           dut.u_pipeline.adc_data;
    assign bus.adc_channel =
           dut.u_pipeline.adc_ch;
    assign bus.adc_valid =
           dut.u_pipeline.adc_valid;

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
        bus.rst_n = 1'b1;
    end

    initial begin
        uvm_config_db#(virtual emg_uvm_if)::
            set(null,"*","vif",bus);

        uvm_config_db#(virtual emg_safety_if)::
            set(null,"*","safety",safety);

        run_test("emg_safety_uvm_test");
    end

endmodule

