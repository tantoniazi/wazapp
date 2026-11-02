//! FFI exports and C header generation.

use std::fs;
use std::path::Path;

/// Generate the C header file at build time.
pub fn generate_header() -> Result<(), Box<dyn std::error::Error>> {
    let header = include_str!("../../include/wazapp_core.h");
    let out_dir = std::env::var("OUT_DIR")?;
    let dest = Path::new(&out_dir).join("wazapp_core.h");
    fs::write(&dest, header)?;
    println!("cargo:rustc-env=WAZAPP_CORE_H={}", dest.display());
    Ok(())
}