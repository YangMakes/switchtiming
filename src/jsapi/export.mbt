///|
/// Accept a complete request and return a self-contained JSON response.
#export_name("audit")
pub fn audit(text : String) -> String {
  @wire.audit(text)
}

///|
/// Reallocate dwell without extending the cycle.
#export_name("balance")
pub fn balance(text : String) -> String {
  @wire.balance(text)
}

///|
/// Check focus samples and measure their best constant phase alignment.
#export_name("trace")
pub fn trace(text : String) -> String {
  @wire.trace(text)
}
