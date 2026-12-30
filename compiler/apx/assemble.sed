# Keep revision 0 decoding, frame checks, row sizing and all instruction
# templates. Adjust only the five trap offsets and the outer file layout.
/(label resolve) / {
 s/(add (u32 241) (mul (sub status (u32 64)) (u32 10)))/(add (u32 64) (mul (sub status (u32 67)) (u32 2)))/
 s/(u32 301)/(u32 70)/g
 s/(u32 311)/(u32 72)/g
}
/(label expand) / {
 # The private input starts with the 16 bytes of the run ID. Plan offsets
 # include that prefix. The first instruction follows the 10 trap bytes.
 s/50331648/50331664/g
 s/(u32 485)/(u32 89)/
 s/(body /(body (use stack_bytes @d741f3611435bc7d48ca71a471bcee57) (use image_prefix @abb640de9d5c6a87b8ac09e551fc9f8a) /
 s/(if (gt used (u32 50331664))/(if (or (gt used (u32 50331664)) (le used (u32 16)))/
 s/(le used delta)/(le (sub used (u32 16)) delta)/
 s/(at input delta)/(at input (add delta (u32 16)))/
 s/(first header) (u32 321)/(add (first header) (u32 16)) (u32 74)/
 # The frozen planner reserves 470 bytes for a Linux executable. APX takes
 # 74 bytes before the rows and nothing after them. Keep the same row budget.
 s/(u32 16777067)/(u32 16776820)/
 s/(let adapter /(let extent /
 s/(let entry_call .* (loop (walk /(let stack (call stack_bytes input used (add (first header) (u32 16)) rows target) (let file_size extent (if (and (gt stack (u32 0)) (le (u32 16777216) (at table target))) (loop (walk /
 # Start with a private header instead of the ELF prefix and exit routines.
 s/(let start_addr .* (let row (sub tick/(let prefix (call image_prefix input params extent (call offset_of (at table target)) stack) (next (pair (loop (dst (first walk)) (i (range (u32 74))) (next (put dst i (at prefix i))) (finish dst)) (pair (add (first header) (u32 16)) (pair (u32 0) (pair (u32 0) (u32 74))))))) (let row (sub tick/
 # At EOF validate both cursors. There is no Linux adapter call.
 s/(if (eq row rows) .* (let fresh /(if (eq row rows) (if (and (eq pc extent) (eq pos used)) (stop (pair 0 (pair (first walk) extent))) (stop (pair 1 (pair (fill u8 16777216 0) (u32 0))))) (let fresh /
 s/(if (eq tick rows) adapter /(if (eq tick rows) extent /
}
