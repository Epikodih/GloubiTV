//! Test : boucle infinie.
use epikodi_sdk::{export_extension, Extension, Value};

#[derive(Default)]
pub struct Looper;

impl Extension for Looper {
    fn call(&mut self, _: &str, _: Value) -> Result<Value, String> {
        let mut n: u64 = 0;
        loop {
            n = std::hint::black_box(n.wrapping_add(1));
        }
    }
}

export_extension!(Looper);
