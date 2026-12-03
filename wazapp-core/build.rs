fn main() -> Result<(), Box<dyn std::error::Error>> {
    // Generate protobuf to OUT_DIR
    let out_dir = std::env::var("OUT_DIR")?;
    prost_build::Config::new()
        .out_dir(&out_dir)
        .compile_protos(&["src/proto/whatsapp.proto"], &["src/proto"])?;

    // Copy C header to OUT_DIR for consumers
    std::fs::copy("include/wazapp_core.h", std::path::Path::new(&out_dir).join("wazapp_core.h"))?;

    // Tell cargo to re-run if these files change
    println!("cargo:rerun-if-changed=src/proto/whatsapp.proto");
    println!("cargo:rerun-if-changed=include/wazapp_core.h");

    Ok(())
}