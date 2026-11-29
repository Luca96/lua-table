# Lua-Table Changelog

## Unreleased

## (0.9.0) 28/11/2026:
- table.info() reports version 0.9.0; new rockspec `luatable-0.9.0-1`
- CI: also runs `spec/regression.lua` on every Lua version and prints the wrapper backend
  (table or userdata) each job uses
- CI: pushing a `vX.Y.Z` tag tests on all interpreters, publishes the rock to LuaRocks and
  creates a GitHub Release with the changelog notes; the scm rockspec (`luarocks install --dev
  luatable`) is refreshed and re-published automatically when it changes
- **breaking:** `require "luatable"` returns its own module and no longer modifies Lua's global
  `table` (no functions added, no `__call` metatable). The module falls back to the standard
  library, so `local table = require "luatable"` still reaches `table.insert`, `table.concat`, ...
- added `table.install()`: opt-in copy of the library functions into the global `table` (and
  `table{...}` as a constructor). Names the global table already has are never overwritten:
  each one is skipped with a warning, and so is an existing metatable; a second call changes
  nothing
- added wrappers: `table.wrap(t)` gives `t` the library's methods without touching `t` (no
  metatable, no copy). String keys on a wrapper are methods only (`w.map`, `w:map(f)`); every other
  key (numbers, booleans, tables) reads and writes the data. String-keyed data is read with
  `w:get(k)` and written with `w:set(k, v)`; assigning `w.name = ...` raises an error
- reading an unknown string key on a wrapper returns `nil` and prints a warning (once per call
  site and key); `table.strict(true)` makes it an error at the caller's line
- added `unwrap`, `iswrapper`, `ismethod`, `set`, and the portable `len`, `pairs`, `ipairs`
  (also as methods); the standard `insert`, `remove`, `concat`, `sort`, `unpack` (and `move`)
  work as methods on wrappers
- **breaking:** `table{...}`, `table(t)`, `new`, `of`, `init`, `zeros`, `ones` and `ofChars` return
  wrappers; `table(t)` / `table.new(t)` no longer set a metatable on `t`. Fixes the known issue
  where `t.sum`, `t.info`, `counts["sort"]` or `valueSet(...)["map"]` returned library functions
- **breaking:** the result kind follows the arguments: functions return a wrapper when one of
  their table arguments is a wrapper and a plain table otherwise (`table.map({1, 2}, f)` is
  plain, `w:map(f)` chains); single values and elements are never wrapped. Operators work on
  wrappers (a plain table is accepted on the other side) and return wrappers
- **breaking:** `init` copies a table init value into plain tables; `clone` and `purify` copy into
  plain tables (a nested wrapper is copied as a wrapper of the copied data)
- flat, deepflat, equal and tostring see through nested wrappers
- README: examples rewritten for wrappers, new "Wrappers" and "Portability" sections; the
  dot-access known issue and the "module instead of global extension" roadmap item are done
- on Lua 5.1 and LuaJIT wrappers are userdata (`#w` works; `pairs(w)`, `ipairs(w)` and `table.*`
  on a wrapper raise an error, use `w:pairs()`, `w:ipairs()`, `w:unwrap()`)

## (0.8.0) 20/11/2026:
- first stable LuaRocks release (only the scm rock was published before): `luarocks install luatable`
- CI: GitHub Actions runs busted on Lua 5.1, 5.2, 5.3, 5.4 and LuaJIT 2.1
- rockspec: requires `lua >= 5.1`; package name is lowercase `luatable`
- table.info() reports version 0.8.0
- added a busted unit test suite (`spec/`)
- fixed group, slide, lshift, rshift and shift on Lua 5.2+ (`unpack` is now `table.unpack`)
- slide now yields only full windows
- fixed max/min without a comparator (they crashed); min now returns the smallest value
- get and haskey no longer report library functions as stored values
- at and get return a stored `false` instead of the default
- range(t, start) no longer runs past the end of the table
- flat and deepflat are now depth-first and keep the original element order (also fixes equal)
- purify keeps numeric keys in ascending order when compacting them
- tostring no longer crashes on tables containing userdata
- lshift and rshift now reject a negative pos
- removed the unused assert_init helper
- cyclic tables no longer cause infinite recursion: flat and deepflat skip references back to an
  ancestor, tostring renders them as `<cycle>`, clone and purify reproduce the cycle in the copy
- clone now keeps shared references shared in the copy (each occurrence used to get its own copy)
- argument errors now report the caller's file and line instead of a line inside luatable.lua
- rockspec: added a busted test section (`luarocks test`) and fixed the source URL (git+https)
- deepflat visits hash keys in a fixed order (numbers, strings, booleans, tables by content,
  then other types), so its output and deep equal (`equal(a, b, true)`) no longer depend on
  `pairs` order
- added table.of(...): always packs its arguments, so `table.of(t)` is `{ t }` (table.new and
  `table(t)` still wrap a single table in place)
- init deep-copies a table init value into each slot instead of sharing one table (behaviour
  change; copies are enhanced tables)
- shuffle is now uniform (Fisher-Yates); every ordering used to have a different probability

## (0.7) 16/07/2018:
- code rewriting: now the library extends the global table object
- removed step iterator (use range instead)
- flatten is renamed to flat (and re-implemented)
- flatten2 is removed
- added table.flatmap()
- removeNils renamed to purify
- removed some table operators: s_empy, s_nempty, s_len, t_len, t_maxlen
- some utils like: sum, mul are moved to operators
- difference renamed into negation
- added table.union, table.deepflat, table.equal
- some operator overloads
- added: lshift, rshift and shift
- added: all, any, allPairs and anyPairs

## (0.6) 01/06/2018:
- new table operator: add
- new table utils: valueList, keyList, valueSequence, difference, interection, 
- unique and occurrences.
- edited valueSet and keySet: now both return a set (not a list of elements)
- fixed Table.new (now init-value can be a string, number, table, ecc..)

## (0.5) 24/05/2018:
- new comparison operators: eq, neq, gt, lt, ge, le 
- new operators: increase, decrease, itself and identity
- removed operators: asc_compare and desc_compare (replaced by Table.ge and Table.le)
- added optional varargs in: each, eachi, map, accept, reject, reduce, maximize and minimize
- edited Table.new: now tables can be created with a value provided by an init-function 
- iterators edited: now range and group returns (index, value) at each iteration
- performance improvement for append and push
- removed Table.pack and replaced by Table.pack2
- fixed a bug in Table.reverse

## (0.4) 12/05/2018:
- change into table utils: key and values are now iterators
- renamed: Table.create to Table.new
- table utils: added find, keySet, valueSet, avg, minimize and maximize
- table operators: added has, hasKey and head
- table init helpers: added Table.ofChars

## (0.3) 05/05/2018:
- fixed a bug into init function 
- introduced table operators, like: at, get, push, append, pop, empty, ...
- new table utils: merge, sort and slice
- new iterators: inverse, group and slide

## (0.2) 01/05/2018:
- added removeNils function, that return a new table without nil values
- tostring now prints even nested tables
- added table init helpers: zeros, ones and create (inspired by python)
- copy function is renamed to clone, and now performs a true clone (deep-copy) of the table

## (0.1) 23/04/2018:
- tostring now prints key-value pairs
- functions does not create anytime a new table, like Table(table). they just return itself.
- table.abs points to math.abs
- eachKeys renamed to each, and each renamed to eachi