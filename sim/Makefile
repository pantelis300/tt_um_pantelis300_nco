#################################################################
IVERILOG					:= iverilog
VVP								:= vvp
IVERILOG_DEFINES	:= -D IVERILOG_SIM_DEBUG -D SIMULATION
IVERILOG_FLAGS		:= -g2012 $(IVERILOG_DEFINES)
#################################################################

TOP_MODULE_NAME		:= nco
RTL_PATH					:= ../src
RTL_SRCS					:= $(RTL_PATH)/nco.v

TB_TOP						:= $(TOP_MODULE_NAME)_tb
BRINGUP_TB_SRCS		:= ../tb/$(TB_TOP).sv

compile: waveform.vcd
test: waves

$(TB_TOP): $(RTL_SRCS) $(BRINGUP_TB_SRCS)
	$(IVERILOG) $(IVERILOG_FLAGS) $(IVERILOG_INCLUDE) \
					$(RTL_SRCS) $(BRINGUP_TB_SRCS) -o $(TB_TOP)

waveform.vcd: $(TB_TOP)
	$(VVP) $(TB_TOP)

waves: waveform.vcd
	gtkwave waveform.vcd -a waves_cfg.gtkw &

lint: $(RTL_SRCS)
	verilator --lint-only -Wall $(RTL_SRCS) +incdir+$(INCLUDE_PATH) 2> lint.log

.PHONY:
clean:
	rm -rf $(TB_TOP) *.vcd *.log *.txt
