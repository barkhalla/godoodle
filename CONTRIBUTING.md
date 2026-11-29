# Contributing

Fork the repository, make your change on a branch and open a pull request. Bug reports and ideas
are welcome as issues too.

## AI

- **Code written with AI tools is fine.** You are responsible for it: read it, run it, and be able
  to explain it in the review.
- **Generative AI art is not accepted.** Godoodle is a tool for people who draw. Icons, logos,
  example doodles, screenshots and GIFs in a pull request must be made by a person.

## Before you open a pull request

1. Run the tests on Godot 4.6 or newer. They must print `GODOODLE: OK`:

   ```sh
   godot --headless --path . --import
   godot --headless --path . res://tests/test.tscn
   ```

2. Add a test to `tests/test.gd` when you change the rules in `addons/godoodle/document.gd`.
3. Build layouts in the `.tscn` scenes in the Godot editor, not in code.
4. Try the change by hand in the editor, and describe what you tried in the pull request.
5. Update the README when the change is something a user will see.

Keep a pull request to one change. Small ones are reviewed faster.

By contributing, you agree that your code is released under the [MIT license](LICENSE).
