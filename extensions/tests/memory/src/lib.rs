//! Test : alloue de la mémoire sans fin.
use epikodi_sdk::{export_extension, Extension, Value};

#[derive(Default)]
pub struct Hog(Vec<Vec<u8>>);

impl Extension for Hog {
    fn call(&mut self, _: &str, _: Value) -> Result<Value, String> {
        loop {
            self.0.push(std::hint::black_box(vec![1u8; 1 << 20]));
        }
    }
}

export_extension!(Hog);
