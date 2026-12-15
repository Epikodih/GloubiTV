//! Test : plante au premier appel.
use epikodi_sdk::{export_extension, Extension, Value};

#[derive(Default)]
pub struct Crash;

impl Extension for Crash {
    fn call(&mut self, _: &str, _: Value) -> Result<Value, String> {
        panic!("plantage volontaire");
    }
}

export_extension!(Crash);
