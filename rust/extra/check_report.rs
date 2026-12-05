
// ---- appended by beatscript-ios scripts/build-xcframework.sh (rust/extra/check_report.rs) ----
/// The checker's whole report as JSON, the one stackdump/beatscript `check` and beatscript.app's `/api/check` give
/// (beatscript-api `check_json`): diagnostics, sections, decks, song_bars, seconds and the `timeline` (lanes, blocks,
/// chips) the read-only Timeline draws. Nothing is staged.
#[uniffi::export]
pub fn beatscript_check_report(text: String) -> String {
    beatscript_api::check_json(&text)
}
