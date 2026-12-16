# Words

The vocabulary the find-needle flow is written in.

- **Needle**: a file or directory you wrote, or the set of them when the
  question names a class. Always paths, in the end.
- **Haystack**: wherever it might be. Several projects wide, and never the
  repository in front of you.
- **Surface**: a place that can testify. `filesystem`, `shell-history`,
  `editor-history`, `transcript`, `git`, `backup`, `service:<name>` for
  anything remote. See [surfaces](surfaces.md).
- **Sample**: a pass over part of a surface. Every ordinary content run is one,
  since a declared haystack narrows location, type or age. A sample is evidence
  that the needle was not in the part looked at, and evidence of nothing else.
- **Sweep**: a pass over the whole of a surface, every axis at its widest. On
  the filesystem that means `--all` and `--any-ext` from the home root or above,
  with the default prunes still applied, since those drop copies rather than
  candidates. Only a sweep clears a surface, and only a content run can be one:
  a name pass reads no file, so however wide it walked it cannot say the surface
  does not hold a needle recalled by its content.
- **Verdict**: `FOUND`, `PROVEN` or `NOT PROVEN`. There is no fourth, and none
  is a negative sentence. `FOUND` rests on a confirmed path and needs no sweep.
  `NOT PROVEN` is a claim about ground covered, so it needs one.
- **Register**: which kind of claim a statement is: a fact in register 1, an
  inference in register 2 labelled as one, a hypothesis in register 3 with the
  test that would kill it. A claim is never printed above the register that
  produced it; `report.md` enforces the order and in prose you do, so a reader
  who stops after register 1 has read only facts. See
  [registers](registers.md).
