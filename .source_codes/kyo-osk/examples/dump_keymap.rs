fn main() {
    print!("{}", kyo_osk::keymap::Keymap::build(&kyo_osk::layout::all_chars()).text);
}
