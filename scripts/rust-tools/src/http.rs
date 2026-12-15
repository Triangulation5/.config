//! Minimal blocking HTTP client backed by the system libcurl (dlopen'd,
//! same pattern as `quickshell/.../utils/watchers/curl.rs`).
//!
//! Replaces reqwest+tokio+hyper+rustls (~100 crates) for the only shapes
//! this binary needs: GET, a couple of headers, status/text/json/bytes.
//! libcurl is already a hard dependency of the watchers and is present on
//! every target this runs on; it also brings mature TLS, redirects and
//! content-decoding for free.

use std::ffi::{c_char, c_int, c_long, c_void, CString};
use std::ptr;

const RTLD_LAZY: c_int = 1;

const CURLOPT_WRITEDATA: c_int = 10001;
const CURLOPT_URL: c_int = 10002;
const CURLOPT_TIMEOUT: c_int = 13;
const CURLOPT_FOLLOWLOCATION: c_int = 52;
const CURLOPT_MAXREDIRS: c_int = 68;
const CURLOPT_NOSIGNAL: c_int = 99;
const CURLOPT_USERAGENT: c_int = 10018;
const CURLOPT_HTTPHEADER: c_int = 10023;
const CURLOPT_ACCEPT_ENCODING: c_int = 10102;
const CURLOPT_WRITEFUNCTION: c_int = 20011;

const CURLINFO_RESPONSE_CODE: c_int = 0x200000 + 2;
const CURL_GLOBAL_DEFAULT: c_long = 3;

extern "C" {
    fn dlopen(filename: *const c_char, flags: c_int) -> *mut c_void;
    fn dlsym(handle: *mut c_void, symbol: *const c_char) -> *mut c_void;
    fn dlclose(handle: *mut c_void) -> c_int;
}

type CurlGlobalInitFn = unsafe extern "C" fn(c_long) -> c_int;
type CurlEasyInitFn = unsafe extern "C" fn() -> *mut c_void;
type CurlEasyCleanupFn = unsafe extern "C" fn(*mut c_void);
type CurlEasyResetFn = unsafe extern "C" fn(*mut c_void);
type CurlEasyPerformFn = unsafe extern "C" fn(*mut c_void) -> c_int;
type CurlEasySetoptFn = unsafe extern "C" fn(*mut c_void, c_int, *const c_void) -> c_int;
type CurlEasyGetinfoFn = unsafe extern "C" fn(*mut c_void, c_int, *mut c_long) -> c_int;
type CurlSlistAppendFn = unsafe extern "C" fn(*mut c_void, *const c_char) -> *mut c_void;
type CurlSlistFreeAllFn = unsafe extern "C" fn(*mut c_void);
type WriteCallback = unsafe extern "C" fn(*const c_char, usize, usize, *mut c_void) -> usize;

/// Single error type for every failure mode (load, transport, status,
/// decode). Call sites only distinguish Ok/Err, exactly as with reqwest.
#[derive(Debug, Clone, Copy)]
pub(crate) struct HttpError;

pub(crate) type HttpResult<T> = Result<T, HttpError>;

struct Lib {
    lib: *mut c_void,
    easy_cleanup: CurlEasyCleanupFn,
    easy_reset: CurlEasyResetFn,
    easy_perform: CurlEasyPerformFn,
    setopt: CurlEasySetoptFn,
    getinfo: CurlEasyGetinfoFn,
    slist_append: CurlSlistAppendFn,
    slist_free_all: CurlSlistFreeAllFn,
}

fn load_lib() -> Option<(Lib, *mut c_void)> {
    unsafe {
        let lib = dlopen(c"libcurl.so.4".as_ptr(), RTLD_LAZY);
        if lib.is_null() {
            return None;
        }
        let sym = |name: &std::ffi::CStr| dlsym(lib, name.as_ptr());
        let global_init_p = sym(c"curl_global_init");
        let easy_init_p = sym(c"curl_easy_init");
        let easy_cleanup_p = sym(c"curl_easy_cleanup");
        let easy_reset_p = sym(c"curl_easy_reset");
        let easy_perform_p = sym(c"curl_easy_perform");
        let setopt_p = sym(c"curl_easy_setopt");
        let getinfo_p = sym(c"curl_easy_getinfo");
        let slist_append_p = sym(c"curl_slist_append");
        let slist_free_all_p = sym(c"curl_slist_free_all");
        if global_init_p.is_null()
            || easy_init_p.is_null()
            || easy_cleanup_p.is_null()
            || easy_reset_p.is_null()
            || easy_perform_p.is_null()
            || setopt_p.is_null()
            || getinfo_p.is_null()
            || slist_append_p.is_null()
            || slist_free_all_p.is_null()
        {
            dlclose(lib);
            return None;
        }
        let global_init: CurlGlobalInitFn =
            std::mem::transmute::<*mut c_void, CurlGlobalInitFn>(global_init_p);
        let easy_init: CurlEasyInitFn =
            std::mem::transmute::<*mut c_void, CurlEasyInitFn>(easy_init_p);
        let _ = global_init(CURL_GLOBAL_DEFAULT);
        let handle = easy_init();
        if handle.is_null() {
            dlclose(lib);
            return None;
        }
        Some((
            Lib {
                lib,
                easy_cleanup: std::mem::transmute(easy_cleanup_p),
                easy_reset: std::mem::transmute(easy_reset_p),
                easy_perform: std::mem::transmute(easy_perform_p),
                setopt: std::mem::transmute(setopt_p),
                getinfo: std::mem::transmute(getinfo_p),
                slist_append: std::mem::transmute(slist_append_p),
                slist_free_all: std::mem::transmute(slist_free_all_p),
            },
            handle,
        ))
    }
}

/// Reusable blocking client. One easy handle is kept and reset per request,
/// matching the reuse pattern the search providers rely on.
pub(crate) struct Client {
    timeout: c_long,
    inner: std::cell::RefCell<Option<(Lib, *mut c_void)>>,
}

impl Client {
    pub(crate) fn new(timeout_secs: u64) -> Self {
        Self {
            timeout: timeout_secs.max(1).min(c_long::MAX as u64) as c_long,
            inner: std::cell::RefCell::new(None),
        }
    }

    pub(crate) fn get<U: AsRef<str>>(&self, url: U) -> Request<'_> {
        Request {
            client: self,
            url: url.as_ref().to_string(),
            headers: Vec::new(),
        }
    }

    fn perform(&self, url: &str, headers: &[(String, String)]) -> HttpResult<(u16, Vec<u8>)> {
        let mut slot = self.inner.borrow_mut();
        if slot.is_none() {
            *slot = load_lib();
        }
        let (lib, handle) = slot.as_ref().ok_or(HttpError)?;
        let c_url = CString::new(url).map_err(|_| HttpError)?;
        let ua = CString::new(crate::config::UA).map_err(|_| HttpError)?;
        let empty = CString::new("").map_err(|_| HttpError)?;
        let mut list: *mut c_void = ptr::null_mut();
        let mut body: Vec<u8> = Vec::new();
        unsafe {
            let h = *handle;
            (lib.easy_reset)(h);
            (lib.setopt)(h, CURLOPT_URL, c_url.as_ptr() as *const c_void);
            (lib.setopt)(h, CURLOPT_TIMEOUT, self.timeout as *const c_void);
            (lib.setopt)(h, CURLOPT_FOLLOWLOCATION, 1usize as *const c_void);
            (lib.setopt)(h, CURLOPT_MAXREDIRS, 10usize as *const c_void);
            (lib.setopt)(h, CURLOPT_NOSIGNAL, 1usize as *const c_void);
            (lib.setopt)(h, CURLOPT_USERAGENT, ua.as_ptr() as *const c_void);
            // "" = decode whatever of gzip/deflate/br/zstd libcurl supports,
            // mirroring reqwest's transparent decompression.
            (lib.setopt)(h, CURLOPT_ACCEPT_ENCODING, empty.as_ptr() as *const c_void);
            for (k, v) in headers {
                if let Ok(c_hdr) = CString::new(format!("{k}: {v}")) {
                    list = (lib.slist_append)(list, c_hdr.as_ptr());
                }
            }
            if !list.is_null() {
                (lib.setopt)(h, CURLOPT_HTTPHEADER, list);
            }
            let cb: WriteCallback = write_cb;
            (lib.setopt)(h, CURLOPT_WRITEFUNCTION, cb as *const c_void);
            (lib.setopt)(h, CURLOPT_WRITEDATA, &mut body as *mut Vec<u8> as *const c_void);
            let rc = (lib.easy_perform)(h);
            if !list.is_null() {
                (lib.slist_free_all)(list);
            }
            if rc != 0 {
                return Err(HttpError);
            }
            let mut status: c_long = 0;
            (lib.getinfo)(h, CURLINFO_RESPONSE_CODE, &mut status);
            Ok((status as u16, body))
        }
    }
}

impl Drop for Client {
    fn drop(&mut self) {
        if let Some((lib, handle)) = self.inner.borrow_mut().take() {
            unsafe {
                (lib.easy_cleanup)(handle);
                dlclose(lib.lib);
            }
        }
    }
}

pub(crate) struct Request<'a> {
    client: &'a Client,
    url: String,
    headers: Vec<(String, String)>,
}

impl Request<'_> {
    pub(crate) fn header(mut self, key: &str, value: &str) -> Self {
        self.headers.push((key.to_string(), value.to_string()));
        self
    }

    pub(crate) fn send(self) -> HttpResult<Response> {
        self.client
            .perform(&self.url, &self.headers)
            .map(|(status, body)| Response { status, body })
    }
}

pub(crate) struct Response {
    status: u16,
    body: Vec<u8>,
}

impl Response {
    pub(crate) fn status(&self) -> u16 {
        self.status
    }

    pub(crate) fn error_for_status(self) -> HttpResult<Self> {
        if self.status >= 400 {
            Err(HttpError)
        } else {
            Ok(self)
        }
    }

    pub(crate) fn text(self) -> HttpResult<String> {
        String::from_utf8(self.body).map_err(|_| HttpError)
    }

    pub(crate) fn bytes(self) -> HttpResult<Vec<u8>> {
        Ok(self.body)
    }

    pub(crate) fn json<T: serde::de::DeserializeOwned>(self) -> HttpResult<T> {
        serde_json::from_slice(&self.body).map_err(|_| HttpError)
    }
}

unsafe extern "C" fn write_cb(
    ptr: *const c_char,
    size: usize,
    nmemb: usize,
    userdata: *mut c_void,
) -> usize {
    let n = size.saturating_mul(nmemb);
    if userdata.is_null() || ptr.is_null() {
        return 0;
    }
    let vec = &mut *(userdata as *mut Vec<u8>);
    vec.extend_from_slice(std::slice::from_raw_parts(ptr as *const u8, n));
    n
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::{Read, Write};
    use std::net::TcpListener;

    fn serve_once(body: &'static [u8], status: &'static str, want_referer: bool) -> u16 {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        std::thread::spawn(move || {
            if let Ok((mut stream, _)) = listener.accept() {
                let mut buf = [0u8; 4096];
                let _ = stream.read(&mut buf);
                let req = String::from_utf8_lossy(&buf);
                if want_referer {
                    assert!(req.contains("Referer: https://example.com/"), "missing Referer: {req}");
                }
                assert!(req.contains("/x"), "bad path: {req}");
                let head = format!(
                    "HTTP/1.1 {status}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                    body.len()
                );
                let _ = stream.write_all(head.as_bytes());
                let _ = stream.write_all(body);
            }
        });
        port
    }

    #[test]
    fn get_text_json_and_status() {
        let port = serve_once(br#"{"ok":true}"#, "200 OK", true);
        let resp = Client::new(5)
            .get(format!("http://127.0.0.1:{port}/x"))
            .header("Referer", "https://example.com/")
            .send()
            .expect("send");
        assert_eq!(resp.status(), 200);
        let value: serde_json::Value = resp.json().expect("json");
        assert_eq!(value["ok"], true);

        let port = serve_once(b"nope", "404 Not Found", false);
        let resp = Client::new(5)
            .get(format!("http://127.0.0.1:{port}/x"))
            .send()
            .expect("send2");
        assert!(resp.error_for_status().is_err());
    }
}
