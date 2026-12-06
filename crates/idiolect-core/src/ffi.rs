use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::ptr;

use crate::aec::AecProcessor;
use crate::denoise::AutoNoiseSuppressor;
use crate::json::{obj, JsonValue};
use crate::IdiolectCore;

pub struct IdiolectHandle {
    core: IdiolectCore,
}

fn cstr_to_string(ptr: *const c_char) -> Option<String> {
    if ptr.is_null() {
        return None;
    }
    unsafe { CStr::from_ptr(ptr).to_str().ok().map(|s| s.to_string()) }
}

fn into_raw_c_string(s: String) -> *mut c_char {
    match CString::new(s) {
        Ok(c) => c.into_raw(),
        Err(_) => CString::new("{\"ok\":false,\"error\":\"interior nul byte\"}")
            .unwrap()
            .into_raw(),
    }
}

#[no_mangle]
pub extern "C" fn idiolect_create(db_path_utf8: *const c_char) -> *mut IdiolectHandle {
    let path = cstr_to_string(db_path_utf8).unwrap_or_else(|| ":memory:".to_string());
    match IdiolectCore::open(&path) {
        Ok(core) => Box::into_raw(Box::new(IdiolectHandle { core })),
        Err(_) => ptr::null_mut(),
    }
}

#[no_mangle]
pub extern "C" fn idiolect_destroy(handle: *mut IdiolectHandle) {
    if !handle.is_null() {
        unsafe {
            drop(Box::from_raw(handle));
        }
    }
}

#[no_mangle]
pub extern "C" fn idiolect_invoke_json(
    handle: *mut IdiolectHandle,
    request_json_utf8: *const c_char,
) -> *mut c_char {
    if handle.is_null() {
        return into_raw_c_string(r#"{"ok":false,"error":"null handle"}"#.to_string());
    }
    let Some(req) = cstr_to_string(request_json_utf8) else {
        return into_raw_c_string(r#"{"ok":false,"error":"invalid utf8 request"}"#.to_string());
    };
    let core = unsafe { &(*handle).core };
    into_raw_c_string(core.invoke_json(&req))
}

#[no_mangle]
pub extern "C" fn idiolect_analyze_pcm(
    handle: *mut IdiolectHandle,
    samples: *const f32,
    sample_count: usize,
    sample_rate: i32,
    update_cadence: i32,
    out_samples: *mut f32,
    out_meta_json: *mut *mut c_char,
) -> usize {
    if handle.is_null() || samples.is_null() || sample_count == 0 {
        if !out_meta_json.is_null() {
            unsafe {
                *out_meta_json =
                    into_raw_c_string(r#"{"ok":false,"error":"invalid pcm args"}"#.to_string());
            }
        }
        return 0;
    }

    let core = unsafe { &(*handle).core };
    let input = unsafe { std::slice::from_raw_parts(samples, sample_count) };
    let sr = if sample_rate > 0 {
        sample_rate as u32
    } else {
        16000
    };

    match core.analyze_pcm(input, sr, update_cadence != 0) {
        Ok((compacted, summary)) => {
            let written = compacted.len().min(sample_count);
            if !out_samples.is_null() && written > 0 {
                unsafe {
                    ptr::copy_nonoverlapping(compacted.as_ptr(), out_samples, written);
                }
            }
            if !out_meta_json.is_null() {
                let json = obj(vec![
                    ("ok", JsonValue::Bool(true)),
                    ("data", summary.to_json()),
                ])
                .to_string();
                unsafe {
                    *out_meta_json = into_raw_c_string(json);
                }
            }
            written
        }
        Err(err) => {
            if !out_meta_json.is_null() {
                let json = obj(vec![
                    ("ok", JsonValue::Bool(false)),
                    ("error", JsonValue::String(err)),
                ])
                .to_string();
                unsafe {
                    *out_meta_json = into_raw_c_string(json);
                }
            }
            0
        }
    }
}

#[no_mangle]
pub extern "C" fn idiolect_free_str(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            drop(CString::from_raw(ptr));
        }
    }
}

#[no_mangle]
pub extern "C" fn idiolect_aec_create() -> *mut AecProcessor {
    Box::into_raw(Box::new(AecProcessor::new()))
}

#[no_mangle]
pub extern "C" fn idiolect_aec_reset(aec: *mut AecProcessor) {
    if !aec.is_null() {
        unsafe {
            (*aec).reset();
        }
    }
}

#[no_mangle]
pub extern "C" fn idiolect_aec_process(
    aec: *mut AecProcessor,
    mic_ptr: *const f32,
    ref_ptr: *const f32,
    len: usize,
    out_ptr: *mut f32,
    out_cap: usize,
) -> usize {
    if aec.is_null() || mic_ptr.is_null() || out_ptr.is_null() || len == 0 || out_cap == 0 {
        return 0;
    }
    let mic = unsafe { std::slice::from_raw_parts(mic_ptr, len) };
    let empty: &[f32] = &[];
    let ref_sig = if ref_ptr.is_null() {
        empty
    } else {
        unsafe { std::slice::from_raw_parts(ref_ptr, len) }
    };
    let cleaned = unsafe { (*aec).process(mic, ref_sig) };
    let written = cleaned.len().min(out_cap);
    if written > 0 {
        unsafe {
            ptr::copy_nonoverlapping(cleaned.as_ptr(), out_ptr, written);
        }
    }
    written
}

#[no_mangle]
pub extern "C" fn idiolect_aec_free(aec: *mut AecProcessor) {
    if !aec.is_null() {
        unsafe {
            drop(Box::from_raw(aec));
        }
    }
}

#[no_mangle]
pub extern "C" fn idiolect_denoise_create() -> *mut AutoNoiseSuppressor {
    Box::into_raw(Box::new(AutoNoiseSuppressor::new()))
}

#[no_mangle]
pub extern "C" fn idiolect_denoise_reset(ns: *mut AutoNoiseSuppressor) {
    if !ns.is_null() {
        unsafe {
            (*ns).reset();
        }
    }
}

#[no_mangle]
pub extern "C" fn idiolect_denoise_process(
    ns: *mut AutoNoiseSuppressor,
    in_ptr: *const f32,
    len: usize,
    out_ptr: *mut f32,
    out_cap: usize,
) -> usize {
    if ns.is_null() || in_ptr.is_null() || out_ptr.is_null() || len == 0 || out_cap == 0 {
        return 0;
    }
    let input = unsafe { std::slice::from_raw_parts(in_ptr, len) };
    let cleaned = unsafe { (*ns).process(input) };
    let written = cleaned.len().min(out_cap);
    if written > 0 {
        unsafe {
            ptr::copy_nonoverlapping(cleaned.as_ptr(), out_ptr, written);
        }
    }
    written
}

#[no_mangle]
pub extern "C" fn idiolect_denoise_free(ns: *mut AutoNoiseSuppressor) {
    if !ns.is_null() {
        unsafe {
            drop(Box::from_raw(ns));
        }
    }
}
