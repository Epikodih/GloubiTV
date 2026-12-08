//! Moteur WebAssembly (interpréteur `wasmi`) : exécute le code d'une
//! extension dans une sandbox.
//!
//! Ce que voit une extension : sa mémoire linéaire et **deux** fonctions
//! importées (module `epikodi`). Pas de fichiers, pas de réseau, pas
//! d'horloge, pas de WASI : tout passe par `host_call`, filtré par les
//! permissions (voir [`GuardedHost`](crate::supervisor::GuardedHost)).
//!
//! ## ABI (version 1)
//!
//! Exports de l'extension :
//!
//! | Export | Signature | Rôle |
//! |---|---|---|
//! | `memory` | mémoire | mémoire linéaire |
//! | `ek_alloc` | `(len: i32) -> i32` | réserve `len` octets, renvoie l'adresse |
//! | `ek_call` | `(name_ptr, name_len, in_ptr, in_len: i32) -> i64` | appelle la fonction `name` avec l'entrée JSON ; renvoie `(ptr << 32) \| len` d'un JSON `{"ok": …}` ou `{"err": "…"}` |
//!
//! Imports fournis par l'hôte (module `epikodi`) :
//!
//! | Import | Signature | Rôle |
//! |---|---|---|
//! | `host_call` | `(ptr, len: i32) -> i32` | exécute l'appel JSON (`{"call": "http_get", …}`) et renvoie la taille de la réponse |
//! | `host_result` | `(ptr: i32)` | copie la réponse à `ptr` (réservé par l'extension) |
//!
//! La réponse d'un `host_call` est `{"ok": …}` ou `{"err": "…"}`.
//!
//! ## Limites
//!
//! - **Carburant** : chaque appel reçoit un budget d'instructions ; une
//!   boucle infinie l'épuise et l'appel s'arrête net (le fil est libéré).
//! - **Mémoire** : la mémoire ne peut pas dépasser [`Limits::memory_bytes`].
//! - **Taille** des messages échangés : [`MAX_MESSAGE`].

use std::path::Path;

use serde_json::Value;
use wasmi::{Caller, Engine, Instance, Linker, Memory, Module, Store, StoreLimits, TypedFunc};

use epikodi_domain::extension::Manifest;

use crate::permissions::HostCall;
use crate::runtime::{ExtensionInstance, ExtensionRuntime, HostBridge, Limits, RuntimeError};

/// Taille maximale d'un message JSON échangé avec l'extension.
pub const MAX_MESSAGE: usize = 8 * 1024 * 1024;
/// Taille maximale du fichier `.wasm`.
pub const MAX_MODULE: u64 = 32 * 1024 * 1024;
/// Instructions par appel (de l'ordre de la seconde d'interprétation).
pub const DEFAULT_FUEL: u64 = 1_000_000_000;

/// Plafonds de ressources, qui retiennent si une allocation a été refusée
/// (le plantage qui suit est alors un dépassement de mémoire).
struct Limiter {
    inner: StoreLimits,
    denied: bool,
}

impl wasmi::ResourceLimiter for Limiter {
    fn memory_growing(
        &mut self,
        current: usize,
        desired: usize,
        maximum: Option<usize>,
    ) -> Result<bool, wasmi::errors::LimiterError> {
        let ok = self.inner.memory_growing(current, desired, maximum)?;
        self.denied |= !ok;
        Ok(ok)
    }

    fn table_growing(
        &mut self,
        current: usize,
        desired: usize,
        maximum: Option<usize>,
    ) -> Result<bool, wasmi::errors::LimiterError> {
        let ok = self.inner.table_growing(current, desired, maximum)?;
        self.denied |= !ok;
        Ok(ok)
    }

    fn instances(&self) -> usize {
        self.inner.instances()
    }

    fn tables(&self) -> usize {
        self.inner.tables()
    }

    fn memories(&self) -> usize {
        self.inner.memories()
    }
}

/// Données attachées au `Store` d'une extension.
struct HostState {
    limits: Limiter,
    /// Pont vers l'hôte, valable seulement pendant un appel (voir
    /// [`WasmInstance::call`]).
    bridge: Option<*mut (dyn HostBridge + 'static)>,
    /// Réponse du dernier `host_call`, en attente de `host_result`.
    pending: Vec<u8>,
}

// Le pointeur n'est utilisé que pendant un appel, sur le fil qui l'a posé.
unsafe impl Send for HostState {}

/// Moteur partagé par toutes les extensions.
pub struct WasmRuntime {
    engine: Engine,
    fuel: u64,
}

impl Default for WasmRuntime {
    fn default() -> Self {
        Self::new(DEFAULT_FUEL)
    }
}

impl WasmRuntime {
    pub fn new(fuel: u64) -> Self {
        let mut config = wasmi::Config::default();
        config.consume_fuel(true);
        Self {
            engine: Engine::new(&config),
            fuel,
        }
    }

    /// Charge un module depuis des octets (tests, outils).
    pub fn instantiate_bytes(
        &self,
        wasm: &[u8],
        limits: Limits,
    ) -> Result<Box<dyn ExtensionInstance>, RuntimeError> {
        let module =
            Module::new(&self.engine, wasm).map_err(|e| RuntimeError::Load(e.to_string()))?;
        let mut store = Store::new(
            &self.engine,
            HostState {
                limits: Limiter {
                    inner: wasmi::StoreLimitsBuilder::new()
                        .memory_size(limits.memory_bytes as usize)
                        .instances(1)
                        .memories(1)
                        .tables(4)
                        .build(),
                    denied: false,
                },
                bridge: None,
                pending: Vec::new(),
            },
        );
        store.limiter(|s| &mut s.limits);
        let mut linker = <Linker<HostState>>::new(&self.engine);
        linker
            .func_wrap(
                "epikodi",
                "host_call",
                |mut caller: Caller<'_, HostState>,
                 ptr: i32,
                 len: i32|
                 -> Result<i32, wasmi::Error> {
                    let bytes = read_guest(&caller, ptr, len)?;
                    let reply = dispatch(caller.data_mut(), &bytes);
                    let out = serde_json::to_vec(&reply).unwrap_or_else(|_| b"{}".to_vec());
                    let n = out.len() as i32;
                    caller.data_mut().pending = out;
                    Ok(n)
                },
            )
            .and_then(|l| {
                l.func_wrap(
                    "epikodi",
                    "host_result",
                    |mut caller: Caller<'_, HostState>, ptr: i32| -> Result<(), wasmi::Error> {
                        let data = std::mem::take(&mut caller.data_mut().pending);
                        let mem = memory_of(&caller)?;
                        mem.write(&mut caller, ptr as u32 as usize, &data)
                            .map_err(|_| wasmi::Error::new("host_result : adresse invalide"))
                    },
                )
            })
            .map_err(|e| RuntimeError::Load(e.to_string()))?;
        // Le carburant compte aussi l'initialisation (`start`).
        store
            .set_fuel(self.fuel)
            .map_err(|e| RuntimeError::Load(e.to_string()))?;
        let instance = linker
            .instantiate_and_start(&mut store, &module)
            .map_err(|e| classify(&e, &mut store))?;
        let memory = instance
            .get_memory(&store, "memory")
            .ok_or_else(|| RuntimeError::Load("export « memory » absent".into()))?;
        let alloc = instance
            .get_typed_func::<i32, i32>(&store, "ek_alloc")
            .map_err(|_| RuntimeError::Load("export « ek_alloc » absent".into()))?;
        let call = instance
            .get_typed_func::<(i32, i32, i32, i32), i64>(&store, "ek_call")
            .map_err(|_| RuntimeError::Load("export « ek_call » absent".into()))?;
        Ok(Box::new(WasmInstance {
            store,
            _instance: instance,
            memory,
            alloc,
            call,
            fuel: self.fuel,
        }))
    }
}

impl ExtensionRuntime for WasmRuntime {
    fn instantiate(
        &self,
        manifest: &Manifest,
        dir: &Path,
        limits: Limits,
    ) -> Result<Box<dyn ExtensionInstance>, RuntimeError> {
        let path = dir.join(&manifest.entry);
        let size = std::fs::metadata(&path)
            .map_err(|e| RuntimeError::Load(format!("{} : {e}", manifest.entry)))?
            .len();
        if size > MAX_MODULE {
            return Err(RuntimeError::Load("module trop volumineux".into()));
        }
        let wasm = std::fs::read(&path)
            .map_err(|e| RuntimeError::Load(format!("{} : {e}", manifest.entry)))?;
        self.instantiate_bytes(&wasm, limits)
    }
}

struct WasmInstance {
    store: Store<HostState>,
    _instance: Instance,
    memory: Memory,
    alloc: TypedFunc<i32, i32>,
    call: TypedFunc<(i32, i32, i32, i32), i64>,
    fuel: u64,
}

impl WasmInstance {
    fn put(&mut self, bytes: &[u8]) -> Result<i32, RuntimeError> {
        let ptr = self
            .alloc
            .call(&mut self.store, bytes.len() as i32)
            .map_err(|e| classify(&e, &mut self.store))?;
        self.memory
            .write(&mut self.store, ptr as u32 as usize, bytes)
            .map_err(|_| RuntimeError::Trap("ek_alloc : adresse invalide".into()))?;
        Ok(ptr)
    }

    fn run(&mut self, function: &str, input: &Value) -> Result<Value, RuntimeError> {
        self.store
            .set_fuel(self.fuel)
            .map_err(|e| RuntimeError::Load(e.to_string()))?;
        self.store.data_mut().limits.denied = false;
        let input = serde_json::to_vec(input).map_err(|e| RuntimeError::Load(e.to_string()))?;
        if input.len() > MAX_MESSAGE {
            return Err(RuntimeError::Load("entrée trop volumineuse".into()));
        }
        let name_ptr = self.put(function.as_bytes())?;
        let in_ptr = self.put(&input)?;
        let packed = self
            .call
            .call(
                &mut self.store,
                (name_ptr, function.len() as i32, in_ptr, input.len() as i32),
            )
            .map_err(|e| classify(&e, &mut self.store))?;
        let ptr = (packed as u64 >> 32) as usize;
        let len = (packed as u64 & 0xFFFF_FFFF) as usize;
        if len > MAX_MESSAGE {
            return Err(RuntimeError::Trap("réponse trop volumineuse".into()));
        }
        let mut out = vec![0u8; len];
        self.memory
            .read(&self.store, ptr, &mut out)
            .map_err(|_| RuntimeError::Trap("réponse hors de la mémoire".into()))?;
        let reply: Value = serde_json::from_slice(&out)
            .map_err(|e| RuntimeError::Trap(format!("réponse illisible : {e}")))?;
        match reply {
            Value::Object(mut m) if m.contains_key("ok") => {
                Ok(m.remove("ok").unwrap_or(Value::Null))
            }
            Value::Object(m) if m.contains_key("err") => {
                let msg = m["err"].as_str().unwrap_or("erreur").to_string();
                if let Some(f) = msg.strip_prefix("unknown_function:") {
                    Err(RuntimeError::MissingFunction(f.trim().to_string()))
                } else {
                    Err(RuntimeError::Extension(msg))
                }
            }
            _ => Err(RuntimeError::Trap("réponse sans « ok » ni « err »".into())),
        }
    }
}

impl ExtensionInstance for WasmInstance {
    fn call(
        &mut self,
        function: &str,
        input: &Value,
        host: &mut dyn HostBridge,
    ) -> Result<Value, RuntimeError> {
        // SAFETY : le pointeur n'est utilisé que par les fonctions hôtes,
        // pendant `run`, sur ce fil ; il est effacé avant de rendre la main
        // (même en cas d'erreur), donc jamais utilisé après la fin de
        // l'emprunt de `host`.
        let ptr: *mut (dyn HostBridge + '_) = host;
        let ptr: *mut (dyn HostBridge + 'static) = unsafe { std::mem::transmute(ptr) };
        self.store.data_mut().bridge = Some(ptr);
        let result = self.run(function, input);
        self.store.data_mut().bridge = None;
        self.store.data_mut().pending.clear();
        result
    }
}

fn memory_of(caller: &Caller<'_, HostState>) -> Result<Memory, wasmi::Error> {
    caller
        .get_export("memory")
        .and_then(|e| e.into_memory())
        .ok_or_else(|| wasmi::Error::new("export « memory » absent"))
}

fn read_guest(caller: &Caller<'_, HostState>, ptr: i32, len: i32) -> Result<Vec<u8>, wasmi::Error> {
    let len = len as u32 as usize;
    if len > MAX_MESSAGE {
        return Err(wasmi::Error::new("message trop volumineux"));
    }
    let mem = memory_of(caller)?;
    let mut buf = vec![0u8; len];
    mem.read(caller, ptr as u32 as usize, &mut buf)
        .map_err(|_| wasmi::Error::new("adresse invalide"))?;
    Ok(buf)
}

/// Exécute un appel de l'extension vers l'hôte. Ne panique jamais : toute
/// erreur devient `{"err": "…"}` côté extension.
fn dispatch(state: &mut HostState, bytes: &[u8]) -> Value {
    let call: HostCall = match serde_json::from_slice(bytes) {
        Ok(c) => c,
        Err(e) => return serde_json::json!({ "err": format!("appel invalide : {e}") }),
    };
    let Some(bridge) = state.bridge else {
        return serde_json::json!({ "err": "hôte indisponible" });
    };
    // SAFETY : voir `WasmInstance::call`.
    let bridge = unsafe { &mut *bridge };
    match bridge.call(call) {
        Ok(v) => serde_json::json!({ "ok": v }),
        Err(e) => serde_json::json!({ "err": e.to_string() }),
    }
}

/// Traduit une erreur du moteur en [`RuntimeError`].
fn classify(e: &wasmi::Error, store: &mut Store<HostState>) -> RuntimeError {
    if e.as_trap_code() == Some(wasmi::TrapCode::OutOfFuel) {
        return RuntimeError::Timeout;
    }
    // Une allocation refusée finit en trap (`unreachable`, échec d'allocation
    // côté Rust) : c'est un dépassement de mémoire.
    if std::mem::take(&mut store.data_mut().limits.denied) {
        return RuntimeError::OutOfMemory;
    }
    RuntimeError::Trap(e.to_string())
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use std::time::Duration;

    /// Module minimal en WAT : `ek_call` renvoie une réponse écrite en dur
    /// selon la longueur du nom de fonction, pour tester le moteur sans
    /// chaîne de compilation WASM.
    pub(crate) const ECHO_WAT: &str = r#"
    (module
      (import "epikodi" "host_call" (func $host_call (param i32 i32) (result i32)))
      (import "epikodi" "host_result" (func $host_result (param i32)))
      (memory (export "memory") 2)
      (global $next (mut i32) (i32.const 4096))
      (data (i32.const 0) "{\"ok\":42}")
      (data (i32.const 64) "{\"call\":\"now\"}")
      (data (i32.const 128) "{\"err\":\"unknown_function: nope\"}")
      (func (export "ek_alloc") (param $len i32) (result i32)
        (local $p i32)
        (local.set $p (global.get $next))
        (global.set $next (i32.add (global.get $next) (local.get $len)))
        (local.get $p))
      (func (export "ek_call") (param $np i32) (param $nl i32) (param $ip i32) (param $il i32) (result i64)
        (local $n i32)
        ;; "now" (3 lettres) : appelle l'hôte et renvoie sa réponse telle quelle
        (if (i32.eq (local.get $nl) (i32.const 3))
          (then
            (local.set $n (call $host_call (i32.const 64) (i32.const 14)))
            (call $host_result (i32.const 2048))
            (return (i64.or (i64.shl (i64.const 2048) (i64.const 32)) (i64.extend_i32_u (local.get $n))))))
        ;; "loop" : boucle infinie
        (if (i32.eq (local.get $nl) (i32.const 4))
          (then (loop $l (br $l))))
        ;; "grow" (4+1) : alloue sans fin
        (if (i32.eq (local.get $nl) (i32.const 5))
          (then (loop $g
            (if (i32.eq (memory.grow (i32.const 16)) (i32.const -1)) (then unreachable))
            (br $g))))
        ;; "crash" (5+1)
        (if (i32.eq (local.get $nl) (i32.const 6)) (then unreachable))
        ;; "unknown" (7)
        (if (i32.eq (local.get $nl) (i32.const 7))
          (then (return (i64.or (i64.shl (i64.const 128) (i64.const 32)) (i64.const 32)))))
        (i64.or (i64.shl (i64.const 0) (i64.const 32)) (i64.const 9))))
    "#;

    struct Clock;
    impl HostBridge for Clock {
        fn call(&mut self, call: HostCall) -> Result<Value, RuntimeError> {
            match call {
                HostCall::Now => Ok(Value::from(1234)),
                _ => Err(RuntimeError::PermissionDenied("non".into())),
            }
        }
    }

    fn load(fuel: u64) -> Box<dyn ExtensionInstance> {
        let wasm = wat::parse_str(ECHO_WAT).unwrap();
        WasmRuntime::new(fuel)
            .instantiate_bytes(
                &wasm,
                Limits {
                    call_timeout: Duration::from_secs(5),
                    memory_bytes: 4 * 1024 * 1024,
                },
            )
            .unwrap()
    }

    #[test]
    fn appel_simple_et_appel_hote() {
        let mut i = load(DEFAULT_FUEL);
        assert_eq!(i.call("x", &Value::Null, &mut Clock).unwrap(), 42);
        assert_eq!(i.call("now", &Value::Null, &mut Clock).unwrap(), 1234);
        assert!(matches!(
            i.call("unknown", &Value::Null, &mut Clock),
            Err(RuntimeError::MissingFunction(f)) if f == "nope"
        ));
    }

    #[test]
    fn boucle_infinie_coupee_par_le_carburant() {
        let mut i = load(5_000_000);
        let t = std::time::Instant::now();
        assert_eq!(
            i.call("loop", &Value::Null, &mut Clock),
            Err(RuntimeError::Timeout)
        );
        assert!(t.elapsed() < Duration::from_secs(5));
    }

    #[test]
    fn memoire_plafonnee() {
        let mut i = load(DEFAULT_FUEL);
        assert_eq!(
            i.call("grow_", &Value::Null, &mut Clock),
            Err(RuntimeError::OutOfMemory)
        );
    }

    #[test]
    fn plantage() {
        let mut i = load(DEFAULT_FUEL);
        assert!(matches!(
            i.call("crash_", &Value::Null, &mut Clock),
            Err(RuntimeError::Trap(_))
        ));
    }

    #[test]
    fn module_invalide_ou_incomplet() {
        let rt = WasmRuntime::default();
        assert!(rt
            .instantiate_bytes(b"pas du wasm", Limits::default())
            .is_err());
        let wasm = wat::parse_str(r#"(module (memory (export "memory") 1))"#).unwrap();
        assert!(matches!(
            rt.instantiate_bytes(&wasm, Limits::default()),
            Err(RuntimeError::Load(_))
        ));
        // Import inconnu (ex. WASI) : refusé, l'extension n'a que l'API hôte.
        let wasm = wat::parse_str(
            r#"(module (import "wasi_snapshot_preview1" "fd_write" (func (param i32 i32 i32 i32) (result i32))))"#,
        )
        .unwrap();
        assert!(rt.instantiate_bytes(&wasm, Limits::default()).is_err());
    }
}
