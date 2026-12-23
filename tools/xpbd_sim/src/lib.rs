mod cable;
mod sheet;

use godot::prelude::*;

struct XpbdSimExtension;

#[gdextension]
unsafe impl ExtensionLibrary for XpbdSimExtension {}
