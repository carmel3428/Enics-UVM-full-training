////////////////////////////////////////////////////////////////////////////////
//
// File name    : exercise_rx_input_data_sequence.sv
// Project name : rx_uvm_environment
// Author       : Oren Ruthstein
// Date Created : 05/2026
// Company      : Enics
//
////////////////////////////////////////////////////////////////////////////////
//
// Description: Simplified base sequence for the basic exercise test.
//              Sends clean packets only — no error injection, no half packets,
//              no remainder buffer (no phase junk to misalign).
//
////////////////////////////////////////////////////////////////////////////////

`ifndef __RX_INPUT_DATA_SEQUENCE
`define __RX_INPUT_DATA_SEQUENCE

import uvm_pkg::*;
`include "uvm_macros.svh"

// =============================================================================
// Class Definition
// -----------------------------------------------------------------------------
// This class extends the standard UVM base library. It inherits core UVM
// functionality including phased execution, factory registration, and logging.
// =============================================================================
class rx_input_data_sequence extends uvm_sequence #(dv_sequence_item #(rx_verification_pack::INPUT_SEQUENCE_ITEM_WIDTH));

    /*-----------------------------------------------------------------------------------
    -- UVM Macros.
    -----------------------------------------------------------------------------------*/
    `uvm_object_utils        (rx_input_data_sequence)
    `uvm_declare_p_sequencer (dv_sequencer #(rx_verification_pack::INPUT_DATA_WIDTH, rx_verification_pack::INPUT_SEQUENCE_ITEM_WIDTH))

    /*------------------------------------------------------------------------------
    -- Parameters.
    ------------------------------------------------------------------------------*/
    rx_generation_parameters parameters;

    /*-------------------------------------------------------------------------------
    -- Members.
    -------------------------------------------------------------------------------*/
    rand rx_item input_data;   // Randomized stimulus field
    static bit   remainder[$]; // Leftover bits carried across invocations for phase misalignment
    rand bit     is_locked;    // Randomized stimulus field — gated by virtual sequence

    /*-------------------------------------------------------------------------------
    -- Constraints
    -------------------------------------------------------------------------------*/
    constraint length_c { // UVM Randomization constraint block
        // Length will be randomized between MIN-MAX and divisible by 4
        input_data.length inside {[rx_verification_pack::MIN_DATA_SIZE:rx_verification_pack::MAX_DATA_SIZE]};
        input_data.length % 4 == 0;
    }

    constraint control_c { // UVM Randomization constraint block
        input_data.control dist {
            0             := this.parameters.CONTROL_ZERO_P,
            [1:$]         := 100 - this.parameters.CONTROL_ZERO_P
        };
    }

    constraint length_error_c { // UVM Randomization constraint block
        if (is_locked) {
            input_data.fixableLength dist {
                0 := 100 - this.parameters.LENGTH_ERROR_P,
                1 := this.parameters.LENGTH_ERROR_P
            };
        } else {
            input_data.fixableLength == 0;
        }
    }

    constraint control_error_c { // UVM Randomization constraint block
        input_data.fixableControl dist {
            0 := 100 - this.parameters.CONTROL_ERROR_P,
            1 := this.parameters.CONTROL_ERROR_P
        };
    }

    constraint parity_error_c { // UVM Randomization constraint block
        input_data.wrongParity dist {
            0 := 100 - this.parameters.PARITY_ERROR_P,
            1 := this.parameters.PARITY_ERROR_P
        };
    }

    /*-------------------------------------------------------------------------------
    -- Constructor
    -------------------------------------------------------------------------------*/
    function new (string name = "rx_input_data_sequence");
        super.new (name);

        // Initialize members
        this.input_data = rx_item ::type_id::create("input_data");
    endfunction

    /*-------------------------------------------------------------------------------
    -- Pre start
    -------------------------------------------------------------------------------*/
    task pre_start();
        // Raise objection
        if ((get_parent_sequence() == null) && (starting_phase != null)) begin
            starting_phase.raise_objection(this, "Starting");
        end
    endtask

    /*------------------------------------------------------------------------------
    -- Pre randomize.
    ------------------------------------------------------------------------------*/
    function void pre_randomize();

        // Get the parameters from the test
        if(!uvm_config_db #(rx_generation_parameters)::get(null, this.get_full_name(), "parameters", this.parameters)) begin
            `uvm_fatal(this.get_name().toupper(), "Couldn't find the generation parameters")
        end

        // Update the parameters in the item
        this.input_data.parameters = this.parameters;
    endfunction

    /*-------------------------------------------------------------------------------
    -- Body
    -- Packs the item into a bit array and sends it as 8-bit chunks.
    -- Remainder bits from a prior junk packet are prepended so the next clean
    -- packet arrives at the DUT with a 1-7 bit phase offset.
    -------------------------------------------------------------------------------*/
    task body();
        bit bit_array[];
        bit bit_queue[$];
        bit [rx_verification_pack::INPUT_SEQUENCE_ITEM_WIDTH-1:0] chunk_data;
        int offset;

        // 1. Pack the item into a bit array
        this.input_data.pack(bit_array);

        // 2. Prepend remainder from previous transaction (may be non-empty after junk)
        foreach(remainder[i])
            bit_queue.push_back(remainder[i]);
        remainder.delete();

        // 3. Append current packet bits
        for(int i = 0; i < bit_array.size(); i++)
            bit_queue.push_back(bit_array[i]);

        // 4. Send full chunks (8 bits at a time)
        while (bit_queue.size() >= rx_verification_pack::INPUT_SEQUENCE_ITEM_WIDTH) begin
            for (int i = rx_verification_pack::INPUT_SEQUENCE_ITEM_WIDTH-1; i >= 0; i--)
                 chunk_data[i] = bit_queue.pop_front();
            `uvm_do_on_with(this.req, this.p_sequencer, {data == chunk_data;})
        end

        // 5. Save any leftover bits for next transaction
        remainder = bit_queue;

        // 6. Junk: append 0-7 fresh random bits so the next clean packet is phase-misaligned
        if (this.input_data.junk) begin
            offset = $urandom_range(0, 7);
            for (int i = 0; i < offset; i++)
                remainder.push_back($urandom_range(0, 1));
        end
    endtask

    /*-------------------------------------------------------------------------------
    -- Post start
    -------------------------------------------------------------------------------*/
    task post_start();

        // Drop objection
        if ((get_parent_sequence() == null) && (starting_phase != null)) begin
            starting_phase.drop_objection(this, "Ending");
        end
    endtask
endclass

`endif // __RX_INPUT_DATA_SEQUENCE
