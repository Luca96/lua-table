-----------------------------------------------------------------------------------------
-- LuaTable: lua tables with superpowers
-----------------------------------------------------------------------------------------
--[[
MIT License

Copyright (c) 2018 Luca Anzalone

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
--]]
-----------------------------------------------------------------------------------------
local setmetatable = setmetatable
local getmetatable = getmetatable
local rawget = rawget
local newproxy = newproxy            -- Lua 5.1 / LuaJIT only
local getinfo = debug and debug.getinfo
local unpack = table.unpack or unpack
local sort   = table.sort
local tostring = tostring
local rawequal = rawequal
local yield  = coroutine.yield
local wrap   = coroutine.wrap
local select = select 
local error  = error 
local print  = print 
local pairs  = pairs 
local ipairs = ipairs 
local type   = type 
local insert = table.insert 
local remove = table.remove 
local concat = table.concat 
local format = string.format 
local random = math.random 
local floor  = math.floor 
local abs    = math.abs
local len    = string.len 
-----------------------------------------------------------------------------------------
-- assertions / warnings
-----------------------------------------------------------------------------------------
local warn = "\27[1;33mWarning at\27[0m"
local term = "\27[1;36m>>>\27[0m"
local err  = "\27[1;31mError at\27[0m"

-- The checks raise errors at level 3 (1 = the check, 2 = the library function,
-- 3 = the code that called it), so the reported position is the caller's line,
-- not a line inside this file. Messages are only formatted when a check fails.
local function assert_table(msg, t)
    if type(t) ~= "table" then
        error(format("%s table.%s(): parameter <table> must be a not-nil table!",
            err, msg), 3)
    end
end

local function assert_table_func(msg, t, f)
    if type(t) ~= "table" then
        error(format("%s table.%s(): require a not-nil table!", err, msg), 3)
    end

    if type(f) ~= "function" then
        error(format("%s table.%s(): require a not-nil function!", err, msg), 3)
    end
end

local function assert_number(fn, num)
    if type(num) ~= "number" then
        error(format("%s table.%s(): require a number!", err, fn), 3)
    end
end

local function assert_true(f, msg, test)
    if not test then
        error(format("%s table.%s(): %s", err, f, msg), 3)
    end
end

local function warn_nil(fn, value)
    if value == nil then
        print(format("%s %s table.%s(): nil value", term, warn, fn))
    end
end

local function warn_if(f, msg, test)
    if test then
        print(format("%s %s table.%s(): %s", term, warn, f, msg))
    end
end
-----------------------------------------------------------------------------------------
-- CLASS
-----------------------------------------------------------------------------------------
-- `table` in this file is the module, not Lua's global table library: the module
-- falls back to the standard library (table.insert, table.concat, ...) through
-- __index, and requiring it never modifies the global table
local std = table
local table = setmetatable({}, { __index = std })
-----------------------------------------------------------------------------------------
-- wrappers
-----------------------------------------------------------------------------------------
-- A wrapper holds a plain table (its data) and gives it the library's methods and
-- operators; the data itself never gets a metatable. Indexing a wrapper with a string
-- key looks up a method (data with string keys is read with :get and written with :set);
-- any other key (numbers, booleans, tables) reads or writes the data.
--
-- Two representations, picked by what the runtime supports:
--  * a table { [DATA] = data } when `#` honours __len on tables (Lua 5.2+);
--  * a newproxy userdata on Lua 5.1 / LuaJIT, where `#` ignores __len on tables but
--    not on userdata (so #w works, and pairs/ipairs/table.* on it fail loudly);
--  * a table again when newproxy is missing (#w is then 0: use w:len()).
local methods = {}       -- name -> function, filled at the end of the file
local strict = false     -- unknown string keys: warn (false) or raise an error (true)
local warned = {}        -- unknown-key warnings already printed, by call site and key

local DATA = {}          -- private key of the data in table wrappers
local LEN_ON_TABLES = #setmetatable({}, { __len = function() return 1 end }) == 1
local proxy = not LEN_ON_TABLES and newproxy and newproxy(true) or nil
local W = proxy and getmetatable(proxy) or {}

local new_wrapper, data_of

if proxy then
   local store = setmetatable({}, { __mode = "k" })

   new_wrapper = function(t)
      local w = newproxy(proxy)   -- shares W with the prototype
      store[w] = t
      return w
   end

   data_of = function(w) return store[w] end
else
   new_wrapper = function(t) return setmetatable({ [DATA] = t }, W) end
   data_of = function(w) return rawget(w, DATA) end
end

local function is_wrapper(x)
   return rawequal(getmetatable(x), W)
end

local function unwrap(x)
-- returns the data and true for a wrapper, x and false for anything else
   if is_wrapper(x) then
      return data_of(x), true
   end

   return x, false
end

local function out(result, wrapped)
-- a function returns a wrapper when (one of) its table arguments was a wrapper
   if wrapped then
      return new_wrapper(result)
   end

   return result
end

local function unknown_key(k)
-- called from __index: level 1 = this, 2 = __index, 3 = the code that indexed
   if strict then
      error(format("%s wrapper.%s: no such method (read data keys with :get(%q))",
         err, k, k), 3)
   end

   local where = "?"

   if getinfo then
      local info = getinfo(3, "Sl")

      if info then
         where = format("%s:%d", info.short_src, info.currentline or 0)
      end
   end

   local id = where .. "\0" .. k

   if not warned[id] then
      warned[id] = true
      print(format("%s %s %s: wrapper.%s: no such method (read data keys with :get(%q))",
         term, warn, where, k, k))
   end
end

W.__index = function(w, k)
   if type(k) ~= "string" then
      return data_of(w)[k]
   end

   local m = methods[k]

   if m == nil then
      unknown_key(k)
   end

   return m
end

W.__newindex = function(w, k, v)
   if type(k) == "string" then
      error(format("%s wrapper.%s: string keys are not assigned directly (use :set(%q, value))",
         err, k, k), 2)
   end

   data_of(w)[k] = v
end

W.__len    = function(w) return #data_of(w) end
W.__pairs  = function(w) return pairs(data_of(w)) end
W.__ipairs = function(w) return ipairs(data_of(w)) end

function table.wrap(t)
-- returns a wrapper around t (no copy); a wrapper is returned as it is
   if is_wrapper(t) then
      return t
   end

   assert_table("wrap", t)

   return new_wrapper(t)
end

function table.unwrap(x)
-- returns the table inside a wrapper; anything else is returned as it is
   return (unwrap(x))
end

function table.iswrapper(x)
   return is_wrapper(x)
end

function table.ismethod(name)
-- true when w[name] is a method of wrappers
   return type(name) == "string" and methods[name] ~= nil
end

function table.strict(on)
-- strict mode: reading an unknown string key on a wrapper raises an error instead of
-- printing a warning. Returns the previous mode.
   local previous = strict
   strict = on and true or false

   return previous
end

function table.len(t)
-- length of a table or of a wrapper's data (portable #, also on Lua 5.1 / LuaJIT)
   local t = unwrap(t)
   assert_table("len", t)

   return #t
end

function table.pairs(t)
   local t = unwrap(t)
   assert_table("pairs", t)

   return pairs(t)
end

function table.ipairs(t)
   local t = unwrap(t)
   assert_table("ipairs", t)

   return ipairs(t)
end

function table.set(t, key, value)
-- stores value at key (any key type); returns t
   local data = unwrap(t)
   assert_table("set", data)
   data[key] = value

   return t
end

local function tostring_rec(t, tab, path)
-- path holds the tables currently being rendered (t and its ancestors):
-- a value found in path is a cycle and is rendered as <cycle>
   path[t] = true

   local b = { "table [" }
   local i = 2

   for k, v in pairs(t) do
      -- a nested wrapper is rendered as its data
      v = unwrap(v)

      -- userdata values are skipped; only advance i when a line is written,
      -- so the buffer never has holes (concat would fail on them)
      if type(v) == "table" then
         local s = path[v] and "<cycle>" or tostring_rec(v, tab .. "  ", path)
         b[i] = format(tab .. "k: %s, v: %s", k, s)
         i = i + 1

      elseif type(v) ~= "userdata" then
         b[i] = format(tab .. "k: %s, v: %s", k, v)
         i = i + 1
      end
   end

   b[i] = (tab .. "]"):sub(3)
   path[t] = nil

   return concat(b, "\n")
end

function table.tostring(t, tab)
-- returns a string representation of the given table (or wrapper)
   return tostring_rec((unwrap(t)), tab or "  ", {})
end

function table.info()
-- print library info
   print [[
   luatable [
      version: 0.9.0,
      author: Luca Anzalone,
      github: https://github.com/Luca96/lua-table
   ]
   ]]
end

-----------------------------------------------------------------------------------------
-- operators (use these with map, reduce, each, ecc..)
-----------------------------------------------------------------------------------------
function table.void()
end

function table.isnil(a)
   return a == nil
end

function table.odd(a)
   return a % 2 == 1
end

function table.even(a)
   return a % 2 == 0
end

function table.half(a)
   return a * .5
end

function table.double(a)
   return a * 2
end

function table.sqr(a)
   return a * a
end

function table.pow(a, b)
   return a ^ b
end

function table.increase(a)
   return a + 1
end

function table.decrease(a)
   return a - 1
end

function table.positive(a)
   return a >= 0
end

function table.negative(a)
   return a < 0
end

function table.itself(a)
   return a
end

function table.identity(a)
   return a == a
end

function table.eq(a, b)
   return a == b
end

function table.neq(a, b)
   return a ~= b
end

function table.gt(a, b)
   return a > b
end

function table.lt(a, b)
   return a < b
end

function table.ge(a, b)
   return a >= b
end

function table.le(a, b)
   return a <= b
end

function table.sum(a, b)
   return a + b
end

function table.sub(a, b)
   return a - b
end

function table.mul(a, b)
   return a * b
end

function table.div(a, b)
   return a / b
end
-----------------------------------------------------------------------------------------
-- iterators
-----------------------------------------------------------------------------------------
function table.iter(t)
-- build an iterator through the given table
   local t = unwrap(t)
   assert_table("iter", t)

   local i = 1

   return function()
      local v = t[i]
      i = i + 1

      return v
   end
end

function table.inverse(t)
-- build an iterator that iterate in reversed order
   local t = unwrap(t)
   assert_table("inverse", t)

   local i = #t

   return function()
      local v = t[i]
      i = i - 1

      return v
   end
end

function table.range(t, start, count, step)
-- build a range iterator
   local t = unwrap(t)
   assert_table ("range", t)
   
   start = start or 1
   step  = step  or 1
   assert_number("range", start)
   assert_number("range", step)

   if count == nil then
      -- default: as many steps as stay inside 1..#t
      local n = #t

      if step > 0 then
         count = floor((n - start) / step) + 1
      elseif step < 0 then
         count = floor((start - 1) / -step) + 1
      else
         count = n
      end

      if count < 0 then count = 0 end
   end

   assert_number("range", count)

   local i = start
   local c = count

   return function()

      if c > 0 then
         local k = i
         local v = t[i]
         i = i + step
         c = c - 1

         return k, v
      end
   end
end

function table.group(t, k)
-- iterate through table by grouping values together (group size is k)
-- in each iteration, the iterator will return a k-tuple
   local t = unwrap(t)
   assert_table("group", t)
   assert_true ("group", "k must be > 0!", (type(k) == "number") and (k > 0))

   local i = 0

   return function()
      local values = {}

      for j = 1, k do
         values[j] = t[i + j]
      end

      i = i + k

      return unpack(values)
   end
end

function table.slide(t, k)
-- iterate through table like a sliding-window of size k
-- in each iteration, the iterator will return a k-tuple
   local t = unwrap(t)
   assert_table("slide", t)
   assert_true ("slide", "k must be > 0!", (type(k) == "number") and (k > 0))
    
   local i = 0

   return function()
      -- only full windows: stop once fewer than k values remain
      if i + k > #t then
         return nil
      end

      local values = {}

      for j = 1, k do
         values[j] = t[i + j]
      end

      i = i + 1

      return unpack(values, 1, k)
   end
end

function table.eachi(t, func, ...)
-- apply the given function to all the elements of the table
   local data = unwrap(t)
   assert_table_func("eachi", data, func)

   for i = 1, #data do
      func(data[i], ...)
   end

   return t
end

function table.each(t, func, ...)
-- apply the given function on all (key, value) pairs of table
   local data = unwrap(t)
   assert_table_func("each", data, func)

   for k, v in pairs(data) do
      func(k, v, ...)
   end

   return t
end

function table.keys(t)
-- iterate over all table keys
   local t = unwrap(t)
   assert_table("keys", t)

   local keys = {}
   local j = 1

   for k, _ in pairs(t) do
      keys[j] = k
      j = j + 1
   end

   j = 1

   return function()
      local k = keys[j]
      j = j + 1

      return k
   end
end

function table.values(t)
-- iterate over all table values
   local t = unwrap(t)
   assert_table("values", t)

   local values = {}
   local k = 1

   for _, v in pairs(t) do
      values[k] = v
      k = k + 1
   end

   k = 1

   return function()
      local v = values[k]
      k = k + 1

      return v
   end
end
-----------------------------------------------------------------------------------------
-- functional utils
-----------------------------------------------------------------------------------------
function table.map(t, func, ...)
-- returns a table which elements are the result of applying the transformation function
   local t, wrapped = unwrap(t)
   assert_table_func("map", t, func)

   local map = {}

   for i = 1, #t do
      map[i] = func(t[i], ...)
   end

   return out(map, wrapped)
end

function table.reduce(t, base, reduction, ...)
-- reduce a table into a single value according to the reduction function, 
-- base is the initial value of the reduction
   local t = unwrap(t)
   assert_table_func("reduce", t, reduction)

   local value = base

   for i = 1, #t do
      value = reduction(value, t[i], ...)
   end

   return value
end

function table.accept(t, criteria, ...)
-- accept elements that matches the criteria
   local t, wrapped = unwrap(t)
   assert_table_func("accept", t, criteria)

   local k  = 1
   local tb = {}

   for i = 1, #t do
      local item = t[i]

      if criteria(item, ...) then
         tb[k] = item
         k = k + 1
      end
   end

   return out(tb, wrapped)
end

function table.reject(t, criteria, ...)
-- remove elements that matches the criteria
   local t, wrapped = unwrap(t)
   assert_table_func("reject", t, criteria)

   local k  = 1
   local tb = {}

   for i = 1, #t do
      local item = t[i]

      if not criteria(item, ...) then
         tb[k] = item
         k = k + 1
      end
   end

   return out(tb, wrapped)
end

-- flat_into, seq_at and compare call each other, so they are declared up front
local flat_into, seq_at, compare

-- rank of each key type in the deepflat order; any other type ranks last
local rank = { number = 1, string = 2, boolean = 3, table = 4 }

seq_at = function(t, i, ctx)
-- returns the i-th value of t's canonical sequence (its deepflat), or nil past
-- the end. The sequence is produced lazily by a coroutine and remembered in
-- ctx.seqs, so a comparison only flattens as far as the first difference.
-- ctx.path holds the ancestors of the table being sorted: like in flat_into,
-- they are cycles, so an ancestor has an empty sequence.
   if ctx.path[t] then
      return nil
   end

   local s = ctx.seqs[t]

   if s == nil then
      local path = {}

      for k in pairs(ctx.path) do
         path[k] = true
      end

      local function emit(v)
         if v ~= nil then
            yield(v)
         end
      end

      s = { n = 0, gen = wrap(function() flat_into(emit, t, true, path) end) }
      ctx.seqs[t] = s
   end

   while s.n < i and s.gen do
      local v = s.gen()

      if v == nil then
         s.gen = nil
      else
         s.n = s.n + 1
         s[s.n] = v
      end
   end

   return s[i]
end

compare = function(a, b, ctx)
-- total order used by deepflat for hash keys: returns -1, 0 or 1.
-- numbers < strings < booleans < tables < other types; tables compare by
-- content (their deepflat, element by element, stopping at the first
-- difference); functions, userdata and threads can only compare by identity.
   if rawequal(a, b) then
      return 0
   end

   local ta, tb = type(a), type(b)
   local ra, rb = rank[ta] or 5, rank[tb] or 5

   if ra ~= rb then
      return ra < rb and -1 or 1
   end

   if ta == "number" then
      -- NaN is not ordered by <, so it goes after every other number
      local na, nb = a ~= a, b ~= b

      if na or nb then
         if na and nb then return 0 end
         return na and 1 or -1
      end

      return a < b and -1 or (b < a and 1 or 0)

   elseif ta == "string" then
      return a < b and -1 or (b < a and 1 or 0)

   elseif ta == "boolean" then
      return a and 1 or -1   -- a ~= b here, so false comes first

   elseif ta == "table" then
      local i = 1

      while true do
         local x, y = seq_at(a, i, ctx), seq_at(b, i, ctx)

         if x == nil or y == nil then
            -- a sequence that ends first (a prefix of the other) comes first
            if x == nil and y == nil then return 0 end
            return x == nil and -1 or 1
         end

         local c = compare(x, y, ctx)

         if c ~= 0 then
            return c
         end

         i = i + 1
      end
   end

   if ta ~= tb then
      return ta < tb and -1 or 1
   end

   local sa, sb = tostring(a), tostring(b)

   return sa < sb and -1 or (sb < sa and 1 or 0)
end

flat_into = function(emit, items, deep, path)
-- depth-first: passes the non-table values of items to emit, in order.
-- The array part (1..#items) comes first; if deep is true, the remaining
-- key-value pairs follow, sorted by key (see compare) and, for keys that
-- compare equal, by value, so the result never depends on pairs order.
-- path holds items and its ancestors: a nested table already in path is a
-- cycle and is skipped. Shared (non-cyclic) tables are flattened each time.
   local n = #items
   path[items] = true

   local function add(v)
      v = unwrap(v)   -- a nested wrapper is flattened as its data

      if type(v) == "table" then
         if not path[v] then
            flat_into(emit, v, deep, path)
         end
      else
         emit(v)
      end
   end

   for i = 1, n do
      add(items[i])
   end

   if deep then
      local entries = {}

      for k, v in pairs(items) do
         local in_array = type(k) == "number" and k >= 1 and k <= n and floor(k) == k

         if not in_array then
            entries[#entries + 1] = { k, v }
         end
      end

      if #entries > 1 then
         -- one context per sort: path is stable while sorting, and the cached
         -- sequences are only valid for that path
         local ctx = { path = path, seqs = {} }

         sort(entries, function(x, y)
            local c = compare(x[1], y[1], ctx)

            if c == 0 then
               c = compare(x[2], y[2], ctx)
            end

            return c < 0
         end)
      end

      for i = 1, #entries do
         add(entries[i][2])
      end
   end

   path[items] = nil
end

local function appender(result)
-- emit function that appends to result (nil values are dropped)
   return function(v)
      result[#result + 1] = v
   end
end

function table.flat(t)
-- flattens a nested table (over int indices - use table.deepflat instead)
   local t, wrapped = unwrap(t)
   assert_table("flat", t)

   local result = {}
   flat_into(appender(result), t, false, {})

   return out(result, wrapped)
end

function table.deepflat(t)
-- flattens a nested table over all key-value pairs: the array part first, then
-- the other keys in sorted order (numbers, strings, booleans, tables by content,
-- then other types by identity)
   local t, wrapped = unwrap(t)
   assert_table("deepflat", t)

   local result = {}
   flat_into(appender(result), t, true, {})

   return out(result, wrapped)
end

function table.flatmap(t, func, ...)
-- every element returned by the transformation function is flattened and then added
-- to the output table
   local t, wrapped = unwrap(t)
   assert_table_func("flatmap", t, func)

   local tb, k = {}, 1
   local flat  = table.flat

   for i = 1, #t do
      local items = unwrap(flat(func(t[i], ...)))

      for j = 1, #items do
         tb[k] = items[j]
         k = k + 1
      end
   end

   return out(tb, wrapped)
end
-----------------------------------------------------------------------------------------
-- utility
-----------------------------------------------------------------------------------------
local function copy_value(v, rec, seen)
-- copies a value met by a recursive copy (clone, purify): a table through rec, a
-- wrapper as a new wrapper around the copy of its data, anything else as it is
   if is_wrapper(v) then
      return new_wrapper(rec(data_of(v), seen))
   end

   if type(v) == "table" then
      return rec(v, seen)
   end

   return v
end

local function purify_rec(t, seen)
-- seen maps each input table to its purified copy; registering the copy
-- before recursing makes cycles (and shared references) map to the same copy
   if seen[t] then
      return seen[t]
   end

   local tb   = {}
   local nums = {}
   seen[t] = tb

   for k, v in pairs(t) do
      if type(k) == "number" then
         nums[#nums + 1] = k
      else
         tb[k] = copy_value(v, purify_rec, seen)
      end
   end

   -- numeric keys are compacted to 1..n in ascending key order
   -- (pairs order is unspecified, so it can't be used directly)
   sort(nums)

   for i = 1, #nums do
      tb[i] = copy_value(t[nums[i]], purify_rec, seen)
   end

   return tb
end

function table.purify(t)
-- recursively removes all nil values along all key-value pairs
   local t, wrapped = unwrap(t)
   assert_table("purify", t)

   return out(purify_rec(t, {}), wrapped)
end

function table.max(t, comparator)
-- return the biggest value inside the table in base of a comparator function
   local t = unwrap(t)
   comparator = comparator or table.gt
   assert_table_func("max", t, comparator)

   local max = t[1]

   for i = 2, #t do
      local item = t[i]

      if comparator(item, max) then
         max = item
      end
   end

   return max
end

function table.min(t, comparator)
-- return the smallest value inside the table in base of a comparator function
   local t = unwrap(t)
   comparator = comparator or table.lt
   assert_table_func("min", t, comparator)

   local min = t[1]

   for i = 2, #t do
      local item = t[i]

      if comparator(item, min) then
         min = item
      end
   end

   return min
end

function table.avg(t)
-- return the average value inside table
   local t = unwrap(t)
   assert_table("avg", t)

   local avg = t[1]
   local len = #t

   if avg == nil then
      return 0
   end

   for i = 2, len do
      avg = avg + t[i]
   end

   return avg / len
end

function table.maximize(t, func, ...)
-- return the value of the table that maximize the function value
   local t = unwrap(t)
   assert_table_func("maximize", t, func)

   local max_val = t[1]
   local max_fun = func(max_val, ...)

   for i = 2, #t do
      local val  = t[i]
      local fval = func(val, ...)

      if fval > max_fun then
         max_fun = fval
         max_val = val
      end
   end

   return max_val
end

function table.minimize(t, func, ...)
-- return the value of the table that minimize the function value
   local t = unwrap(t)
   assert_table_func("minimize", t, func)

   local min_val = t[1]
   local min_fun = func(min_val, ...)

   for i = 2, #t do
      local val  = t[i]
      local fval = func(val, ...)

      if fval < min_fun then
         min_fun = fval
         min_val = val
      end
   end

   return min_val
end

function table.sample(t)
-- returns a random element of the table
   local t = unwrap(t)
   assert_table("sample", t)

   local size = #t

   if size > 0 then
      return t[random(size)]
   end
end

function table.shuffle(t)
-- mix the values inside the given table (Fisher-Yates: every ordering is
-- equally likely)
   local data = unwrap(t)
   assert_table("shuffle", data)

   for i = #data, 2, -1 do
      local k = random(i)
      data[i], data[k] = data[k], data[i]
   end

   return t
end

function table.reverse(t)
-- return a table which values are in opposite order
   local data = unwrap(t)
   assert_table("reverse", data)

   local n = #data
   local m = floor(n * .5)

   for i = 1, m do
      local k = n - i + 1
      data[i], data[k] = data[k], data[i]
   end

   return t
end

function table.slice(t, i, j)
-- return a portion of the input table that ranges to i from j
-- nil values are ignored
   local t, wrapped = unwrap(t)
   assert_table("slice", t)
   local n = #t
   j = j or n
   i = i or 1
   assert_number("slice", i)
   assert_number("slice", j)

   if i < 0 then
      i = n + 1 + i
      if i < 1 then i = 1 end
   end

   if j < 0 then
      j = n + 1 + j
      if j < 1 then j = 1 end
   end

   warn_if("slice", i .. " > " .. j, i > j)

   local part = {}
   local n = 1

   for k = i, j do
      local v = t[k]

      if v ~= nil then
         part[n] = v
         n = n + 1
      end
   end

   return out(part, wrapped)
end

function table.find(t, value)
-- find a value inside the given table, it returns the value's index
-- of the first occurrence if finded otherwise it returns nil
   local t = unwrap(t)
   assert_table("find", t)

   for i = 1, #t do
      if t[i] == value then
         return i
      end
   end

   return nil
end

local function clone_rec(t, seen)
-- seen maps each original table to its copy; registering the copy before
-- recursing reproduces cycles and keeps shared references shared
   if seen[t] then
      return seen[t]
   end

   local copy = {}
   seen[t] = copy

   for k, v in pairs(t) do
      copy[k] = copy_value(v, clone_rec, seen)
   end

   return copy
end

function table.clone(t)
-- clone recursively each key-value pair of the input table
   local t, wrapped = unwrap(t)
   assert_table("clone", t)

   return out(clone_rec(t, {}), wrapped)
end

function table.merge(t1, t2)
-- return a new table which values are taken by both t1 and t2
-- it doesn't remove duplicates (use table.union instead)
   local t1, w1 = unwrap(t1)
   local t2, w2 = unwrap(t2)
   assert_table("merge", t1)
   assert_table("merge", t2)

   local merged = {}
   local k = 1

   for i = 1, #t1 do
      merged[k] = t1[i]
      k = k + 1
   end

   for i = 1, #t2 do
      merged[k] = t2[i]
      k = k + 1
   end

   return out(merged, w1 or w2)
end

function table.unique(t)
-- remove all duplicates in table (useful to create a table as a set)
   local t, wrapped = unwrap(t)
   assert_table("unique", t)

   local set = {}
   local tmp = {}
   local k = 1

    for i = 1, #t do
        local v = t[i]

        if tmp[v] == nil then
            tmp[v] = true
            set[k] = v
            k = k + 1
        end
    end

    return out(set, wrapped)
end

function table.keyList(t)
-- return a list of keys of the given table
   local t, wrapped = unwrap(t)
   assert_table("keyList", t)

   local list = {}
   local i = 1

   for k, _ in pairs(t) do
      list[i] = k
      i = i + 1
   end

   return out(list, wrapped)
end

function table.valueList(t)
-- return a list of values of the given table
   local t, wrapped = unwrap(t)
   assert_table("valueList", t)

   local list = {}
   local k = 1

   for _, v in pairs(t) do
      list[k] = v
      k = k + 1
   end

   return out(list, wrapped)
end

function table.valueSequence(t)
-- return a sequence of values, instead of valueList it consider only 
-- elements from index 1 to #table (values along keys are ignored)
   local t, wrapped = unwrap(t)
   assert_table("valueSequence", t)

   local seq = {}

   for i = 1, #t do
        seq[i] = t[i]
   end

   return out(seq, wrapped)
end

function table.equal(t1, t2, deep)
-- check if t1 contains the same elements contained in t2, if deep is true
-- the equality is spread among all key-value pairs (so not only to int indices)
   deep = deep or false
   local t1 = unwrap(t1)
   local t2 = unwrap(t2)
   assert_table("equal", t1)
   assert_table("equal", t2)

   local v1 = deep and table.deepflat(t1) or table.flat(t1) 
   local v2 = deep and table.deepflat(t2) or table.flat(t2)
   local l1 = #v1
   local l2 = #v2

   if l1 == l2 then
      -- compare each values
      for i = 1, l1 do
         if v1[i] ~= v2[i] then
            return false
         end
      end

      return true
   end

   return false
end

function table.all(t, predicate)
-- returns true if all elements of table t satisfy the given predicate
   local t = unwrap(t)
   assert_table_func("all", t, predicate)

   for i = 1, #t do
      if not predicate(t[i]) then
         return false
      end
   end

   return true
end

function table.allPairs(t, predicate)
-- returns true if all key-pair elements of table t satisfy the given predicate
   local t = unwrap(t)
   assert_table_func("allPairs", t, predicate)

   for _, v in pairs(t) do
      if not predicate(v) then
         return false
      end
   end

   return true
end

function table.any(t, predicate)
-- returns true if at least an elements of table t satisfy the given predicate
   local t = unwrap(t)
   assert_table_func("any", t, predicate)

   for i = 1, #t do
      if predicate(t[i]) then
         return true
      end
   end

   return false
end

function table.anyPairs(t, predicate)
-- returns true if at least a key-pair of table t satisfy the given predicate
   local t = unwrap(t)
   assert_table_func("anyPairs", t, predicate)

   for _, v in pairs(t) do
      if predicate(v) then
         return true
      end
   end

   return false
end
-----------------------------------------------------------------------------------------
-- set utility
-----------------------------------------------------------------------------------------
function table.union(t1,  t2)
-- return a new table that is the union of t1 and t2
   local t1, w1 = unwrap(t1)
   local t2, w2 = unwrap(t2)
   assert_table("union", t1)
   assert_table("union", t2)

   local tb = {}
   local k  = 1 

   for i = 1, #t1 do
      tb[k] = t1[i]
      k = k + 1
   end

   for i = 1, #t2 do
      tb[k] = t2[i]
      k = k + 1
   end

   return out(table.unique(tb), w1 or w2)
end

function table.negation(t1, t2)
-- return a new table which values are in t1 but not in t2
   local t1, w1 = unwrap(t1)
   local t2, w2 = unwrap(t2)
   assert_table("negation", t1)
   assert_table("negation", t2)

   local diff = {}
   local keys = {}
   local size = #t1
   local k = 1
    
   for _, v in ipairs(t2) do
      keys[v] = true
   end

   for i = 1, size do
      local v = t1[i]

      if not keys[v] then
         diff[k] = v
         k = k + 1
      end
   end

   return out(diff, w1 or w2)
end

function table.intersect(t1, t2)
-- return a new table which values are both in t1 and t2
   local t1, w1 = unwrap(t1)
   local t2, w2 = unwrap(t2)
   assert_table("intersect", t1)
   assert_table("intersect", t2)

   local set = {}
   local len = #t1
   local t = {}
   local k = 1

   for _, v in ipairs(t2) do
      set[v] = true
   end

   for i = 1, len do
      local v = t1[i]

      if set[v] then
         t[k] = v
         k = k + 1
      end
   end

   return out(t, w1 or w2)
end

function table.keySet(t)
-- return a set of keys of the given table
   local t, wrapped = unwrap(t)
   assert_table("keySet", t)

   local set = {}

   for k, _ in pairs(t) do
      set[k] = true
   end

   return out(set, wrapped)
end

function table.valueSet(t)
-- return a set of values of the given table
   local t, wrapped = unwrap(t)
   assert_table("valueSet", t)

   local set = {}

   for _, v in pairs(t) do
      set[v] = true
   end

   return out(set, wrapped)
end
-----------------------------------------------------------------------------------------
-- table operators (no table check on self!)
-----------------------------------------------------------------------------------------
function table:at(index, default)
-- returns the element at the given index, if index is negative it starts
-- counting from the end of the table and then returning the element.
-- 'at' works with integer indices, use get for other key-values (as index).
-- optionally you can specify a default-value that is returned in case
-- table[index] is nil.
   local self = unwrap(self)
   assert_number("at", index)

   -- negative index counts from the end
   if index < 0 then
      index = #self + index + 1
   end

   -- explicit nil check: a stored false must not be replaced by the default
   local v = self[index]

   if v == nil then
      return default
   end

   return v
end

function table:get(key, default)
-- returns the element at the given key, if element is nil it returns an
-- optional default value.
-- rawget: only stored values count, never what a metatable's __index provides
   local v = rawget((unwrap(self)), key)

   if v == nil then
      return default
   end

   return v
end

function table:append(...)
-- insert one or more elements at the end of the table
   local data = unwrap(self)
   local len = #data
   local elements = { ... }

   for i = 1, #elements do
      data[len + i] = elements[i]
   end

   return self
end

function table:push(...)
-- insert one or more elements at the begin of the table
   local data = unwrap(self)
   local elements = { ... }

   for i = #elements, 1, -1 do
      insert(data, 1, elements[i])
   end

   return self
end

function table:pop()
-- remove and return the last element into the table
   local data = unwrap(self)

   return remove(data, #data)
end

function table:head()
-- remove and return the first element into the table
   return remove((unwrap(self)), 1)
end

function table:last()
-- return the last element into the table
   local data = unwrap(self)

   return data[#data]
end

function table:first()
-- return the first value into the table
   return (unwrap(self))[1]
end

function table:clear(remove_pairs)
-- empties the given table, if remove_pairs is true: all key-val pairs will be removed
   local data = unwrap(self)

   if remove_pairs == true then
      --
      for k, v in pairs(data) do
         data[k] = nil
      end
   else
      --
      for i = 1, #data do
         data[i] = nil
      end
   end

   return self
end

function table:has(value)
-- return true if it finds the given value, otherwise returns false
   return table.find(self, value) ~= nil
end

function table:haskey(key)
-- returns true if a value is stored at key (library functions don't count)
   return rawget((unwrap(self)), key) ~= nil
end

function table:empty()
-- check if the table has 0 elements, it not consider key pairs.
   return #(unwrap(self)) == 0
end

function table:lshift(pos)
-- left shift the content of the table of 'pos' positions. It returns the 
-- shifted elements that are below the first index of the table.
   local self = unwrap(self)
   pos = pos or 0
   assert_true("lshift", "<pos> must be a number >= 0!", type(pos) == "number" and pos >= 0)

   local s, k = {}, 1

   for i = 1, pos do
      s[k] = remove(self, 1)
      k = k + 1
   end

   return unpack(s) 
end

function table:rshift(pos)
-- remove and returns all the elements of the table that are above #self - pos.
   local self = unwrap(self)
   pos = pos or 0
   assert_true("rshift", "<pos> must be a number >= 0!", type(pos) == "number" and pos >= 0)

   local s, k = {}, 0
   local size = #self

   if size < pos then
      pos = size
   end

   for i = 1, pos do
      s[pos - k] = remove(self, size - i + 1)
      k = k + 1
   end

   return unpack(s)
end

function table:shift(pos)
-- calls table.lshift if pos is negative or table.rshift is pos is positive
   pos = pos or 0
   assert_number("shift", pos)

   if pos >= 0 then
      return table.rshift(self, pos)
   end

   return table.lshift(self, pos * -1)
end
-----------------------------------------------------------------------------------------
-- constructors:
-----------------------------------------------------------------------------------------
function table.new(...)
-- creates a wrapper: around the given table when it is the only argument (no copy;
-- a wrapper is returned as it is), otherwise around a new table of the arguments
   local t = { ... }

   if #t == 1 and is_wrapper(t[1]) then
      return t[1]
   end

   if #t == 1 and type(t[1]) == "table" then
      -- the table is created from an old one
      t = t[1]
   end

   return new_wrapper(t)
end

function table.of(...)
-- creates a wrapper whose elements are exactly the given arguments.
-- Unlike table.new, a single table argument becomes the only element
-- (table.of(t) is { t }).
   return new_wrapper({ ... })
end

function table.init(size, def, ...)
-- fill a new wrapper with a custom init value or function.
-- a function is called as def(i, ...) for each slot; a table is deep-copied
-- into each slot (copies are plain tables), so slots never share it
   assert_number("init", size)

   local t = {}
   def = unwrap(def)

   if type(def) == "function" then
      --
      for i = 1, size do
         t[i] = def(i, ...)
      end
   elseif type(def) == "table" then
      -- a fresh seen per slot: copies share nothing with each other
      for i = 1, size do
         t[i] = clone_rec(def, {})
      end
   else
      --
      for i = 1, size do
         t[i] = def
      end
   end

   return new_wrapper(t)
end

function table.zeros(size)
-- a new wrapper of size zeros
   assert_number("zeros", size)

   local t = {}

   for i = 1, size do
      t[i] = 0
   end

   return new_wrapper(t)
end

function table.ones(size)
-- a new wrapper of size ones
   assert_number("ones", size)

   local t = {}

   for i = 1, size do
      t[i] = 1
   end

   return new_wrapper(t)
end

function table.ofChars(string)
-- a new wrapper of the characters of the given string
   assert_true("ofChars", "require a valid string!", type(string) == "string")

   local t = {}
   local n = string:len()

   for i = 1, n do
      t[i] = string:sub(i, i)
   end

   return new_wrapper(t)
end
-----------------------------------------------------------------------------------------
-- operator overloads and printing (on wrappers)
-----------------------------------------------------------------------------------------
W.__tostring = table.tostring
W.__eq  = table.equal
W.__add = table.union
W.__sub = table.negation
W.__mul = table.intersect
W.__concat = table.merge
-----------------------------------------------------------------------------------------
-----------------------------------------------------------------------------------------
-- wrapper methods: the library functions that take the table as first argument (the
-- same function objects, so argument errors still point at the caller) and the
-- standard table functions, applied to the data
-----------------------------------------------------------------------------------------
for _, name in ipairs {
   "tostring", "iter", "inverse", "range", "group", "slide", "eachi", "each", "keys",
   "values", "map", "reduce", "accept", "reject", "flat", "deepflat", "flatmap", "purify",
   "max", "min", "avg", "maximize", "minimize", "sample", "shuffle", "reverse", "slice",
   "find", "clone", "merge", "unique", "keyList", "valueList", "valueSequence", "equal",
   "all", "allPairs", "any", "anyPairs", "union", "negation", "intersect", "keySet",
   "valueSet", "at", "get", "append", "push", "pop", "head", "last", "first", "clear",
   "has", "haskey", "empty", "lshift", "rshift", "shift",
   "unwrap", "len", "pairs", "ipairs", "set",
} do
   methods[name] = table[name]
end

for _, name in ipairs { "insert", "remove", "concat", "sort", "unpack", "move" } do
   local f = name == "unpack" and unpack or std[name]

   if f then
      methods[name] = function(self, ...) return f(data_of(self), ...) end
   end
end
-----------------------------------------------------------------------------------------
-- install: opt-in extension of Lua's global table
-----------------------------------------------------------------------------------------
local function call_new(_, ...)
-- table{...} / table(...) as a constructor
   return table.new(...)
end

function table.install()
-- copies the library functions into Lua's global table and makes it callable like the
-- module. A name the global table already has is never overwritten: it is skipped
-- with a warning (and so is an existing metatable). Calling it again changes nothing.
-- Returns the module.
   for name, f in pairs(table) do
      if name ~= "install" then
         local current = rawget(std, name)

         if current == nil then
            std[name] = f
         else
            warn_if("install", format("skipped '%s': the global table already has it", name),
               not rawequal(current, f))
         end
      end
   end

   local mt = getmetatable(std)

   if mt == nil then
      setmetatable(std, { __call = call_new })
   else
      warn_if("install", "the global table already has a metatable: table{...} is not installed",
         not (type(mt) == "table" and mt.__call == call_new))
   end

   return table
end
-----------------------------------------------------------------------------------------
getmetatable(table).__call = call_new

return table
-----------------------------------------------------------------------------------------