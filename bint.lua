--[[--
lua-bint - v0.7.0 - 22/Dec/2026
Eduardo Bart - edub4rt@gmail.com
https://github.com/edubart/lua-bint

Small portable arbitrary-precision integer arithmetic library in pure Lua for
computing with large integers.

Different from most arbitrary-precision integer libraries in pure Lua out there this one
uses an array of lua integers as underlying data-type in its implementation instead of
using strings or large tables, this make it efficient for working with fixed width integers
and to make bitwise operations.

## Design goals

The main design goal of this library is to be small, correct, self contained and use few
resources while retaining acceptable performance and feature completeness.

The library is designed to follow recent Lua integer semantics, this means that
integer overflow wraps around,
signed integers are implemented using two-complement arithmetic rules,
integer division operations rounds towards minus infinity,
any mixed operations with float numbers promotes the value to a float,
and the usual division/power operation always promotes to floats.

The library is designed to be possible to work with only unsigned integer arithmetic
when using the proper methods.

All the lua arithmetic operators (+, -, *, //, /, %) and bitwise operators (&, |, ~, <<, >>)
are implemented as metamethods.

The integer size must be fixed in advance and the library is designed to be more efficient when
working with integers of sizes between 64-4096 bits. If you need to work with really huge numbers
without size restrictions then use another library. This choice has been made to have more efficiency
in that specific size range.

## Usage

First on you should require the bint file including how many bits the bint module will work with,
by calling the returned function from the require, for example:

```lua
local bint = require 'bint'(1024)
```

For more information about its arguments see @{newmodule}.
Then when you need create a bint, you can use one of the following functions:

* @{bint.fromuinteger} (convert from lua integers, but read as unsigned integer)
* @{bint.frominteger} (convert from lua integers, preserving the sign)
* @{bint.frombase} (convert from arbitrary bases, like hexadecimal)
* @{bint.fromstring} (convert from arbitrary string, support binary/hexadecimal/decimal)
* @{bint.trunc} (convert from lua numbers, truncating the fractional part)
* @{bint.new} (convert from anything, asserts on invalid integers)
* @{bint.tobint} (convert from anything, returns nil on invalid integers)
* @{bint.parse} (convert from anything, returns a lua number as fallback)
* @{bint.zero}
* @{bint.one}
* `bint`

You can also call `bint` as it is an alias to `bint.new`.
In doubt use @{bint.new} to create a new bint.

Then you can use all the usual lua numeric operations on it,
all the arithmetic metamethods are implemented.
When you are done computing and need to get the result,
get the output from one of the following functions:

* @{bint.touinteger} (convert to a lua integer, wraps around as an unsigned integer)
* @{bint.tointeger} (convert to a lua integer, wraps around, preserves the sign)
* @{bint.tonumber} (convert to lua float, losing precision)
* @{bint.tobase} (convert to a string in any base)
* @{bint.__tostring} (convert to a string in base 10)
* @{bint.__concat} (concatenate as a string in base 10)

To output a very large integer with no loss you probably want to use @{bint.tobase}
or call `tostring` to get a string representation.

## Precautions

All library functions can be mixed with lua numbers,
this makes easy to mix operations between bints and lua numbers,
however the user should take care in some situations:

* Don't mix integers and float operations if you want to work with integers only,
floats that can be represented by a lua integer are treated as integers.
* Don't use the regular equal operator ('==') to compare values from this library,
unless you know in advance that both values are of the same primitive type,
otherwise it will always return false, use @{bint.eq} to be safe.
* Don't pass fractional numbers to functions that an integer is expected
* Don't mix operations between bint classes with different sizes as this is not supported, most
operations will throw errors and the equal operator ('==') will always return false.
* Remember that casting back to lua integers or numbers precision can be lost.
* For dividing while preserving integers use the @{bint.__idiv} (the '//' operator).
* For doing power operation preserving integers use the @{bint.ipow} function.
* Configure the proper integer size you intend to work with, otherwise large integers may wrap around.

## License

MIT, see end of file.

]]

-- Returns number of bits of the internal lua integer type.
local function luainteger_bitsize()
  local n, i = -1, 0
  repeat
    n, i = n >> 16, i + 16
  until n==0
  return i
end

local getmetatable, setmetatable = getmetatable, setmetatable
local assert, type, tonumber, tostring = assert, type, tonumber, tostring
local math_type = math.type
local math_floor = math.floor
local math_abs = math.abs
local math_ceil = math.ceil
local math_modf = math.modf
local math_maxinteger = math.maxinteger
local math_tointeger = math.tointeger
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_concat = table.concat
local table_move = table.move
local table_unpack = table.unpack

local memo = {}

--- Create a new bint module representing integers of the desired bit size.
-- This is the returned function when `require 'bint'` is called.
-- @function newmodule
-- @param bits Number of bits for the integer representation, must be multiple of wordbits and
-- at least 64.
-- @param[opt] wordbits Number of the bits for the internal word,
-- defaults to half of Lua's integer size.
local function newmodule(bits, wordbits)

local intbits = luainteger_bitsize()
bits = bits or 256
wordbits = wordbits or (intbits // 2)
bits, wordbits = bits | 0, wordbits | 0 -- integral floats must be converted to integers

-- Memoize bint modules
local memoindex = bits * 64 + wordbits
if memo[memoindex] and memo[memoindex].bits == bits then
  return memo[memoindex]
end

-- Validate
assert(wordbits >= 8, 'wordbits must be at least 8')
assert(bits % wordbits == 0, 'bitsize is not multiple of word bitsize')
assert(wordbits <= intbits // 2, 'word bitsize must be half of the lua integer bitsize')
assert(bits >= 64, 'bitsize must be >= 64')
assert(bits % 8 == 0, 'bitsize must be multiple of 8')

-- Create bint module
local bint = {}
bint.__index = bint

--- Number of bits representing a bint instance.
bint.bits = bits

-- Constants used internally
local BINT_BITS = bits
local BINT_BYTES = bits // 8
local BINT_WORDBITS = wordbits
local BINT_SIZE = BINT_BITS // BINT_WORDBITS
local BINT_WORDMAX = (1 << BINT_WORDBITS) - 1
local BINT_WORDMSB = (1 << (BINT_WORDBITS - 1))
local BINT_INTSIZE = (intbits + BINT_WORDBITS - 1) // BINT_WORDBITS -- words that hold a lua integer
local BINT_LEPACKFMT = '<'..('I'..(wordbits // 8)):rep(BINT_SIZE)
local BINT_MATHMININTEGER, BINT_MATHMAXINTEGER
local BINT_MININTEGER

-- Create a new bint by copying words, unpacking is faster because it allocates only once,
-- but the lua stack limits how many words can be unpacked.
local function bint_fromwords(words)
  if BINT_SIZE <= 4096 then
    return setmetatable({table_unpack(words)}, bint)
  end
  return setmetatable(table_move(words, 1, BINT_SIZE, 1, {}), bint)
end

-- Words of the 0 value.
local ZERO_WORDS = {}
for i=1,BINT_SIZE do
  ZERO_WORDS[i] = 0
end

--- Create a new bint with 0 value.
function bint.zero()
  return bint_fromwords(ZERO_WORDS)
end
local bint_zero = bint.zero

--- Create a new bint with 1 value.
function bint.one()
  local x = bint_zero()
  x[1] = 1
  return x
end
local bint_one = bint.one

-- Convert a value to a lua integer without losing precision.
local function tointeger(x)
  return math_tointeger(tonumber(x))
end

--- Create a bint from an unsigned integer.
-- Treats signed integers as an unsigned integer.
-- @param x A value to initialize from convertible to a lua integer.
-- @return A new bint or nil in case the input cannot be represented by an integer.
-- @see bint.frominteger
function bint.fromuinteger(x)
  x = tointeger(x)
  if x then
    local n = bint_zero()
    for i=1,BINT_INTSIZE do
      n[i] = x & BINT_WORDMAX
      x = x >> BINT_WORDBITS
    end
    return n
  end
  return nil
end
local bint_fromuinteger = bint.fromuinteger

--- Create a bint from a signed integer.
-- @param x A value to initialize from convertible to a lua integer.
-- @return A new bint or nil in case the input cannot be represented by an integer.
-- @see bint.fromuinteger
function bint.frominteger(x)
  x = tointeger(x)
  if x then
    local n = bint_zero()
    for i=1,x < 0 and BINT_SIZE or BINT_INTSIZE do
      n[i] = x & BINT_WORDMAX
      x = x // (BINT_WORDMAX + 1) -- shift right preserving the sign
    end
    return n
  end
  return nil
end
local bint_frominteger = bint.frominteger

-- Compute an amount of digits of a base that always fits in a word, and the base raised to that amount.
local function getbasestep(base)
  local step, basepow = 0, 1
  local limit = (BINT_WORDMSB - 1) // base
  repeat
    step = step + 1
    basepow = basepow * base
  until basepow >= limit
  return step, basepow
end

--- Create a bint from a string of the desired base.
-- @param s The string to be converted from,
-- must have only alphanumeric and '+-' characters, spaces around the number are ignored.
-- @param[opt] base Base that the number is represented, defaults to 10.
-- Must be at least 2 and at most 36.
-- @return A new bint or nil in case the conversion failed.
function bint.frombase(s, base)
  if type(s) ~= 'string' then
    return nil
  end
  base = tointeger(base or 10)
  if not (base and base >= 2 and base <= 36) then
    -- number base is too large
    return nil
  end
  local step, basepow = getbasestep(base)
  if #s <= step * (intbits // BINT_WORDBITS) then
    -- string is small, use tonumber (faster)
    return bint_frominteger(tonumber(s, base))
  end
  local sign, int = s:match('^%s*([+-]?)(%w+)%s*$')
  if not (sign and int) then
    -- invalid integer string representation
    return nil
  end
  local n = bint_zero()
  for i=(#int - 1) % step + 1,#int,step do -- only the first part may have fewer digits
    local carry = tonumber(int:sub(math_max(i-step+1, 1), i), base)
    if not carry then
      -- invalid integer string representation
      return nil
    end
    -- multiply by the base power and add the digits, each part read makes n at most one word longer
    for j=1,math_min((i - 1) // step + 1, BINT_SIZE) do
      carry = carry + n[j] * basepow
      n[j] = carry & BINT_WORDMAX
      carry = carry >> BINT_WORDBITS
    end
  end
  if sign == '-' then
    n:_unm()
  end
  return n
end
local bint_frombase = bint.frombase

--- Create a new bint from a string.
-- The string can by a decimal number, binary number prefixed with '0b' or hexadecimal number prefixed with '0x'.
-- @param s A string convertible to a bint, spaces around the number are ignored.
-- @return A new bint or nil in case the conversion failed.
-- @see bint.frombase
function bint.fromstring(s)
  if type(s) ~= 'string' then
    return nil
  end
  if s:find('^%s*[+-]?[0-9]+%s*$') then
    return bint_frombase(s, 10)
  elseif s:find('^%s*[+-]?0[xX][0-9a-fA-F]+%s*$') then
    return bint_frombase(s:gsub('0[xX]', '', 1), 16)
  elseif s:find('^%s*[+-]?0[bB][01]+%s*$') then
    return bint_frombase(s:gsub('0[bB]', '', 1), 2)
  end
  return nil
end
local bint_fromstring = bint.fromstring

--- Create a new bint from a buffer of little-endian bytes.
-- @param buffer Buffer of bytes, extra bytes are trimmed from the right, missing bytes are padded to the right.
-- @raise An assert is thrown in case buffer is not an string.
-- @return A bint.
function bint.fromle(buffer)
  assert(type(buffer) == 'string', 'buffer is not a string')
  if BINT_WORDBITS % 8 ~= 0 then -- words are not made of whole bytes, convert using 8 bit words
    return bint_frombase(newmodule(BINT_BITS, 8).fromle(buffer):tobase(16), 16)
  end
  if #buffer < BINT_BYTES then -- add missing bytes to the right, extra bytes are ignored by unpack
    buffer = buffer..('\x00'):rep(BINT_BYTES - #buffer)
  end
  local x = setmetatable({BINT_LEPACKFMT:unpack(buffer)}, bint)
  x[BINT_SIZE+1] = nil -- discard the position returned by unpack
  return x
end

--- Create a new bint from a buffer of big-endian bytes.
-- @param buffer Buffer of bytes, extra bytes are trimmed from the left, missing bytes are padded to the left.
-- @raise An assert is thrown in case buffer is not an string.
-- @return A bint.
function bint.frombe(buffer)
  assert(type(buffer) == 'string', 'buffer is not a string')
  if BINT_WORDBITS % 8 ~= 0 then -- words are not made of whole bytes, convert using 8 bit words
    return bint_frombase(newmodule(BINT_BITS, 8).frombe(buffer):tobase(16), 16)
  end
  if #buffer < BINT_BYTES then -- add missing bytes to the left, extra bytes are ignored by unpack
    buffer = ('\x00'):rep(BINT_BYTES - #buffer)..buffer
  end
  local x = setmetatable({BINT_LEPACKFMT:unpack(buffer:reverse())}, bint)
  x[BINT_SIZE+1] = nil -- discard the position returned by unpack
  return x
end

--- Create a new bint from a value.
-- @param x A value convertible to a bint (string, number or another bint).
-- @return A new bint, guaranteed to be a new reference in case needed.
-- @raise An assert is thrown in case x is not convertible to a bint.
-- @see bint.tobint
-- @see bint.parse
function bint.new(x)
  if getmetatable(x) ~= bint then
    local ty = type(x)
    if ty == 'number' then
      x = bint_frominteger(x)
    else -- gives nil when x is not a string
      x = bint_fromstring(x)
    end
    assert(x, 'value cannot be represented by a bint')
    return x
  end
  -- return a clone
  return bint_fromwords(x)
end
local bint_new = bint.new

--- Convert a value to a bint if possible.
-- @param x A value to be converted (string, number or another bint).
-- @param[opt] clone A boolean that tells if a new bint reference should be returned.
-- Defaults to false.
-- @return A bint or nil in case the conversion failed.
-- @see bint.new
-- @see bint.parse
function bint.tobint(x, clone)
  if getmetatable(x) == bint then
    if not clone then
      return x
    end
    -- return a clone
    return bint_fromwords(x)
  end
  local ty = type(x)
  if ty == 'number' then
    return bint_frominteger(x)
  elseif ty == 'string' then
    return bint_fromstring(x)
  end
  return nil
end
local tobint = bint.tobint

--- Convert a value to a bint if possible otherwise to a lua number.
-- Useful to prepare values that you are unsure if it's going to be an integer or float.
-- @param x A value to be converted (string, number or another bint).
-- @param[opt] clone A boolean that tells if a new bint reference should be returned.
-- Defaults to false.
-- @return A bint or a lua number or nil in case the conversion failed.
-- @see bint.new
-- @see bint.tobint
function bint.parse(x, clone)
  local i = tobint(x, clone)
  if i then
    return i
  end
  return tonumber(x)
end
local bint_parse = bint.parse

--- Convert a bint to an unsigned integer.
-- Note that large unsigned integers may be represented as negatives in lua integers.
-- Note that lua cannot represent values larger than 64 bits,
-- in that case integer values wrap around.
-- @param x A bint or a number to be converted into an unsigned integer.
-- @return An integer or nil in case the input cannot be represented by an integer.
-- @see bint.tointeger
function bint.touinteger(x)
  if getmetatable(x) == bint then
    local n = 0
    for i=BINT_INTSIZE,1,-1 do
      n = (n << BINT_WORDBITS) | x[i]
    end
    return n
  end
  return tointeger(x)
end
local bint_touinteger = bint.touinteger

--- Convert a bint to a signed integer.
-- Note that lua cannot represent values larger than 64 bits,
-- in that case integer values wrap around.
-- @param x A bint or value to be converted into a signed integer.
-- @return An integer or nil in case the input cannot be represented by an integer.
-- @see bint.touinteger
function bint.tointeger(x)
  return bint_touinteger(x) -- lua integers also use two's complement, thus the bits are the same
end
local bint_tointeger = bint.tointeger

-- Convert a bit count to a lua integer, a bint that does not fit is replaced by the largest count,
-- or when wrap is true, by a count that is congruent to it modulo the bit size.
local function bint_assert_tointeger(x, wrap)
  if getmetatable(x) == bint then
    local n, neg = 0, x:isneg()
    x = neg and -x or x
    for i=BINT_SIZE,1,-1 do
      if n > (math_maxinteger >> BINT_WORDBITS) then
        n = wrap and bint.umod(x, BINT_BITS):tointeger() or math_maxinteger
        break
      end
      n = (n << BINT_WORDBITS) | x[i]
    end
    return neg and -n or n
  end
  x = tointeger(x)
  if not x then
    error('value has no integer representation')
  end
  return x
end

--- Convert a bint to a lua float in case integer would wrap around or lua integer otherwise.
-- Different from @{bint.tointeger} the operation does not wrap around integers,
-- but digits precision are lost in the process of converting to a float.
-- @param x A bint or value to be converted into a lua number.
-- @return A lua number or nil in case the input cannot be represented by a number.
-- @see bint.tointeger
function bint.tonumber(x)
  if getmetatable(x) == bint then
    if x <= BINT_MATHMAXINTEGER and x >= BINT_MATHMININTEGER then
      return bint_tointeger(x)
    end
    return tonumber(tostring(x))
  end
  return tonumber(x)
end
local bint_tonumber = bint.tonumber

-- Compute base letters to use in bint.tobase
local BASE_LETTERS = {}
do
  for i=1,36 do
    BASE_LETTERS[i-1] = ('0123456789abcdefghijklmnopqrstuvwxyz'):sub(i,i)
  end
end

--- Convert a bint to a string in the desired base.
-- @param x The bint to be converted from.
-- @param[opt] base Base to be represented, defaults to 10.
-- Must be at least 2 and at most 36.
-- @param[opt] unsigned Whether to output as an unsigned integer.
-- Defaults to false for base 10 and true for others.
-- When unsigned is false the symbol '-' is prepended in negative values.
-- @return A string representing the input, or nil in case the base is invalid or
-- the input is not convertible to an integer.
function bint.tobase(x, base, unsigned)
  x = tobint(x)
  if not x then
    -- x is a fractional float or something else
    return nil
  end
  base = tointeger(base or 10)
  if not (base and base >= 2 and base <= 36) then
    -- number base is too large
    return nil
  end
  if unsigned == nil then
    unsigned = base ~= 10
  end
  local isxneg = x:isneg()
  if (base == 10 and not unsigned) or (base == 16 and unsigned and not isxneg) then
    if x <= BINT_MATHMAXINTEGER and x >= BINT_MATHMININTEGER then
      -- integer is small, use tostring or string.format (faster)
      local n = bint_tointeger(x)
      return base == 10 and tostring(n) or string_format('%x', n)
    end
  end
  local ss = {}
  local neg = not unsigned and isxneg
  x = neg and x:abs() or bint_new(x)
  if x:iszero() then
    return '0'
  end
  local step, basepow = getbasestep(base)
  -- serialize base digits
  local size = BINT_SIZE
  repeat
    -- single word division
    local carry = 0
    for i=size,1,-1 do
      carry = (carry << BINT_WORDBITS) | x[i]
      x[i] = carry // basepow
      carry = carry % basepow
    end
    -- skip leading zeros
    while size > 0 and x[size] == 0 do
      size = size - 1
    end
    -- digit division
    for _=1,step do
      if size == 0 and carry == 0 then
        -- stop on leading zeros
        break
      end
      ss[#ss+1] = BASE_LETTERS[carry % base]
      carry = carry // base
    end
  until size == 0
  if neg then
    ss[#ss+1] = '-'
  end
  return table_concat(ss):reverse() -- digits were serialized from right to left
end

local function bint_assert_convert(x)
  return getmetatable(x) == bint and x or assert(tobint(x), 'value has no integer representation')
end

--- Convert a bint to a buffer of little-endian bytes.
-- @param x A bint or lua integer.
-- @param[opt] trim If true, zero bytes on the right are trimmed.
-- @return A buffer of bytes representing the input.
-- @raise Asserts in case input is not convertible to an integer.
function bint.tole(x, trim)
  x = bint_assert_convert(x)
  if BINT_WORDBITS % 8 ~= 0 then -- words are not made of whole bytes, convert using 8 bit words
    return newmodule(BINT_BITS, 8).frombase(x:tobase(16), 16):tole(trim)
  end
  local s = BINT_LEPACKFMT:pack(table_unpack(x))
  if trim then
    s = s:reverse():gsub('^\x00+', ''):reverse() -- an unanchored pattern would take quadratic time
    if s == '' then
      s = '\x00'
    end
  end
  return s
end

--- Convert a bint to a buffer of big-endian bytes.
-- @param x A bint or lua integer.
-- @param[opt] trim If true, zero bytes on the left are trimmed.
-- @return A buffer of bytes representing the input.
-- @raise Asserts in case input is not convertible to an integer.
function bint.tobe(x, trim)
  x = bint_assert_convert(x)
  if BINT_WORDBITS % 8 ~= 0 then -- words are not made of whole bytes, convert using 8 bit words
    return newmodule(BINT_BITS, 8).frombase(x:tobase(16), 16):tobe(trim)
  end
  local s = BINT_LEPACKFMT:pack(table_unpack(x)):reverse()
  if trim then
    s = s:gsub('^\x00+', '')
    if s == '' then
      s = '\x00'
    end
  end
  return s
end

--- Check if a number is 0 considering bints.
-- @param x A bint or a lua number.
function bint.iszero(x)
  if getmetatable(x) == bint then
    for i=1,BINT_SIZE do
      if x[i] ~= 0 then
        return false
      end
    end
    return true
  end
  return x == 0
end

--- Check if a number is 1 considering bints.
-- @param x A bint or a lua number.
function bint.isone(x)
  if getmetatable(x) == bint then
    if x[1] ~= 1 then
      return false
    end
    for i=2,BINT_SIZE do
      if x[i] ~= 0 then
        return false
      end
    end
    return true
  end
  return x == 1
end

--- Check if a number is -1 considering bints.
-- @param x A bint or a lua number.
function bint.isminusone(x)
  if getmetatable(x) == bint then
    for i=1,BINT_SIZE do
      if x[i] ~= BINT_WORDMAX then
        return false
      end
    end
    return true
  end
  return x == -1
end
local bint_isminusone = bint.isminusone

--- Check if the input is a bint.
-- @param x Any lua value.
function bint.isbint(x)
  return getmetatable(x) == bint
end

--- Check if the input is a lua integer or a bint.
-- @param x Any lua value.
function bint.isintegral(x)
  return getmetatable(x) == bint or math_type(x) == 'integer'
end

--- Check if the input is a bint or a lua number.
-- @param x Any lua value.
function bint.isnumeric(x)
  return getmetatable(x) == bint or type(x) == 'number'
end

--- Get the number type of the input (bint, integer or float).
-- @param x Any lua value.
-- @return Returns "bint" for bints, "integer" for lua integers,
-- "float" from lua floats or nil otherwise.
function bint.type(x)
  if getmetatable(x) == bint then
    return 'bint'
  end
  return math_type(x)
end

--- Check if a number is negative considering bints.
-- Zero is guaranteed to never be negative for bints.
-- @param x A bint or a lua number.
function bint.isneg(x)
  if getmetatable(x) == bint then
    return x[BINT_SIZE] & BINT_WORDMSB ~= 0
  end
  return x < 0
end
local bint_isneg = bint.isneg

--- Check if a number is positive considering bints.
-- @param x A bint or a lua number.
function bint.ispos(x)
  if getmetatable(x) == bint then
    return not x:isneg() and not x:iszero()
  end
  return x > 0
end

--- Check if a number is even considering bints.
-- @param x A bint or a lua number.
function bint.iseven(x)
  if getmetatable(x) == bint then
    return x[1] & 1 == 0
  end
  return math_abs(x) % 2 == 0
end

--- Check if a number is odd considering bints.
-- @param x A bint or a lua number.
function bint.isodd(x)
  if getmetatable(x) == bint then
    return x[1] & 1 == 1
  end
  return math_abs(x) % 2 == 1
end

--- Create a new bint with the maximum possible integer value.
function bint.maxinteger()
  local x = bint_zero()
  for i=1,BINT_SIZE-1 do
    x[i] = BINT_WORDMAX
  end
  x[BINT_SIZE] = BINT_WORDMAX ~ BINT_WORDMSB
  return x
end

--- Create a new bint with the minimum possible integer value.
function bint.mininteger()
  local x = bint_zero()
  x[BINT_SIZE] = BINT_WORDMSB
  return x
end

--- Bitwise left shift a bint in one bit (in-place).
function bint:_shlone()
  local wordbitsm1 = BINT_WORDBITS - 1
  for i=BINT_SIZE,2,-1 do
    self[i] = ((self[i] << 1) | (self[i-1] >> wordbitsm1)) & BINT_WORDMAX
  end
  self[1] = (self[1] << 1) & BINT_WORDMAX
  return self
end

--- Bitwise right shift a bint in one bit (in-place).
function bint:_shrone()
  local wordbitsm1 = BINT_WORDBITS - 1
  for i=1,BINT_SIZE-1 do
    self[i] = ((self[i] >> 1) | (self[i+1] << wordbitsm1)) & BINT_WORDMAX
  end
  self[BINT_SIZE] = self[BINT_SIZE] >> 1
  return self
end

--- Increment a bint by one (in-place).
function bint:_inc()
  for i=1,BINT_SIZE do
    local v = (self[i] + 1) & BINT_WORDMAX
    self[i] = v
    if v ~= 0 then -- no carry
      break
    end
  end
  return self
end

--- Increment a number by one considering bints.
-- @param x A bint or a lua number to increment.
function bint.inc(x)
  local ix = tobint(x, true)
  if ix then
    return ix:_inc()
  end
  return x + 1
end

--- Decrement a bint by one (in-place).
function bint:_dec()
  for i=1,BINT_SIZE do
    local v = (self[i] - 1) & BINT_WORDMAX
    self[i] = v
    if v ~= BINT_WORDMAX then -- no borrow
      break
    end
  end
  return self
end

--- Decrement a number by one considering bints.
-- @param x A bint or a lua number to decrement.
function bint.dec(x)
  local ix = tobint(x, true)
  if ix then
    return ix:_dec()
  end
  return x - 1
end

--- Assign a bint to a new value (in-place).
-- @param y A value to be copied from.
-- @raise Asserts in case inputs are not convertible to integers.
function bint:_assign(y)
  y = bint_assert_convert(y)
  for i=1,BINT_SIZE do
    self[i] = y[i]
  end
  return self
end

--- Take absolute of a bint (in-place).
function bint:_abs()
  if self:isneg() then
    self:_unm()
  end
  return self
end

--- Take absolute of a number considering bints.
-- @param x A bint or a lua number to take the absolute.
function bint.abs(x)
  local ix = tobint(x, true)
  if ix then
    return ix:_abs()
  end
  return math_abs(x)
end
local bint_abs = bint.abs

--- Take the floor of a number considering bints.
-- @param x A bint or a lua number to perform the floor operation.
-- @raise Asserts in case the result does not fit in a lua integer, unless x is a bint.
function bint.floor(x)
  if getmetatable(x) == bint then
    return bint_new(x)
  end
  return bint_new(math_floor(tonumber(x)))
end

--- Take ceil of a number considering bints.
-- @param x A bint or a lua number to perform the ceil operation.
-- @raise Asserts in case the result does not fit in a lua integer, unless x is a bint.
function bint.ceil(x)
  if getmetatable(x) == bint then
    return bint_new(x)
  end
  return bint_new(math_ceil(tonumber(x)))
end

--- Wrap around bits of an integer (discarding left bits) considering bints.
-- @param x A bint or a lua integer.
-- @param y Number of right bits to preserve.
function bint.bwrap(x, y)
  x, y = bint_assert_convert(x), bint_assert_tointeger(y)
  if y <= 0 then
    return bint_zero()
  end
  x = bint_new(x)
  -- mask the word at the wrapping bit, then clear all words above it
  local last = y // BINT_WORDBITS + 1
  for i=last,BINT_SIZE do
    x[i] = i == last and x[i] & ((1 << (y % BINT_WORDBITS)) - 1) or 0
  end
  return x
end

--- Rotate left integer x by y bits considering bints.
-- @param x A bint or a lua integer.
-- @param y Number of bits to rotate.
function bint.brol(x, y)
  x, y = bint_assert_convert(x), bint_assert_tointeger(y, true) % BINT_BITS
  return (x << y):_bor(x >> (BINT_BITS - y))
end

--- Rotate right integer x by y bits considering bints.
-- @param x A bint or a lua integer.
-- @param y Number of bits to rotate.
function bint.bror(x, y)
  x, y = bint_assert_convert(x), bint_assert_tointeger(y, true) % BINT_BITS
  return (x >> y):_bor(x << (BINT_BITS - y))
end

--- Truncate a number to a bint.
-- Float numbers are truncated, that is, the fractional part is discarded.
-- @param x A number to truncate.
-- @return A new bint or nil in case the input does not fit in a lua integer or is not a number.
function bint.trunc(x)
  if getmetatable(x) ~= bint then
    x = tonumber(x)
    return x and bint_frominteger((math_modf(x)))
  end
  return bint_new(x)
end

--- Take maximum between two numbers considering bints.
-- @param x A bint or lua number to compare.
-- @param y A bint or lua number to compare.
-- @return A bint or a lua number. Guarantees to return a new bint for integer values.
function bint.max(x, y)
  local ix, iy = tobint(x), tobint(y)
  if ix and iy then
    return bint_new(ix > iy and ix or iy)
  end
  return bint_parse(math_max(x, y), true)
end

--- Take minimum between two numbers considering bints.
-- @param x A bint or lua number to compare.
-- @param y A bint or lua number to compare.
-- @return A bint or a lua number. Guarantees to return a new bint for integer values.
function bint.min(x, y)
  local ix, iy = tobint(x), tobint(y)
  if ix and iy then
    return bint_new(ix < iy and ix or iy)
  end
  return bint_parse(math_min(x, y), true)
end

--- Add an integer to a bint (in-place).
-- @param y An integer to be added.
-- @raise Asserts in case inputs are not convertible to integers.
function bint:_add(y)
  y = bint_assert_convert(y)
  local carry = 0
  for i=1,BINT_SIZE do
    local tmp = self[i] + y[i] + carry
    carry = tmp >> BINT_WORDBITS
    self[i] = tmp & BINT_WORDMAX
  end
  return self
end

--- Add two numbers considering bints.
-- @param x A bint or a lua number to be added.
-- @param y A bint or a lua number to be added.
function bint.__add(x, y)
  local ix, iy = tobint(x), tobint(y)
  if ix and iy then
    local z = bint_zero()
    local carry = 0
    for i=1,BINT_SIZE do
      local tmp = ix[i] + iy[i] + carry
      carry = tmp >> BINT_WORDBITS
      z[i] = tmp & BINT_WORDMAX
    end
    return z
  end
  return bint_tonumber(x) + bint_tonumber(y)
end

--- Subtract an integer from a bint (in-place).
-- @param y An integer to subtract.
-- @raise Asserts in case inputs are not convertible to integers.
function bint:_sub(y)
  y = bint_assert_convert(y)
  local borrow = 0
  for i=1,BINT_SIZE do
    local res = self[i] - y[i] - borrow
    self[i] = res & BINT_WORDMAX
    borrow = (res >> BINT_WORDBITS) & 1
  end
  return self
end

--- Subtract two numbers considering bints.
-- @param x A bint or a lua number to be subtracted from.
-- @param y A bint or a lua number to subtract.
function bint.__sub(x, y)
  local ix, iy = tobint(x), tobint(y)
  if ix and iy then
    local z = bint_zero()
    local borrow = 0
    for i=1,BINT_SIZE do
      local res = ix[i] - iy[i] - borrow
      z[i] = res & BINT_WORDMAX
      borrow = (res >> BINT_WORDBITS) & 1
    end
    return z
  end
  return bint_tonumber(x) - bint_tonumber(y)
end

-- Count the words of a bint ignoring the high ones that are zero, at least one is counted.
local function getsize(x)
  for i=BINT_SIZE,2,-1 do
    if x[i] ~= 0 then
      return i
    end
  end
  return 1
end

--- Multiply two numbers considering bints.
-- @param x A bint or a lua number to multiply.
-- @param y A bint or a lua number to multiply.
function bint.__mul(x, y)
  local ix, iy = tobint(x), tobint(y)
  if ix and iy then
    local z = bint_zero()
    local xsize, ysize = getsize(ix), getsize(iy)
    if ysize == 1 then -- swap, because one long row is faster than many short ones
      ix, iy, xsize, ysize = iy, ix, 1, xsize
    end
    local ystart = 1
    while ystart < ysize and iy[ystart] == 0 do -- skip zeros in the low words
      ystart = ystart + 1
    end
    local wordmax, nbits, size = BINT_WORDMAX, BINT_WORDBITS, BINT_SIZE -- locals are faster than upvalues
    for j=0,xsize-1 do
      local a = ix[j+1]
      if a ~= 0 then
        -- the sum fits in an unsigned lua integer, (2^n-1)^2 + 2*(2^n-1) = 2^(2n)-1 for n bit words
        local carry, last = 0, j + ysize
        for i=j+ystart,last < size and last or size do
          carry = carry + a * iy[i-j] + z[i]
          z[i] = carry & wordmax
          carry = carry >> nbits
        end
        if last < size then -- the word after the row is still zero
          z[last+1] = carry
        end
      end
    end
    return z
  end
  return bint_tonumber(x) * bint_tonumber(y)
end

--- Check if bints are equal.
-- @param x A bint to compare.
-- @param y A bint to compare.
function bint.__eq(x, y)
  if getmetatable(x) ~= getmetatable(y) then -- not bints of the same size
    return false
  end
  for i=1,BINT_SIZE do
    if x[i] ~= y[i] then
      return false
    end
  end
  return true
end

-- Convert a float to a bint when it can represent the exact same value.
local function bint_fromfloat(x)
  if math_type(x) == 'float' and x % 1 == 0 and x >= -2.0^(BINT_BITS-1) and x < 2.0^(BINT_BITS-1) then
    local n, ax = bint_zero(), math_abs(x)
    for i=1,BINT_SIZE do
      n[i] = ax % (BINT_WORDMAX + 1) | 0
      ax = ax // (BINT_WORDMAX + 1)
    end
    return x < 0 and n:_unm() or n
  end
end

-- Convert x to a lua number to compare with y, a float that no bint can represent.
-- When y is out of the bint range, any bint compares to it like zero does.
-- Otherwise y is fractional, and rounding only happens to bints larger than any fractional float.
-- This is not true for strings, their values may be rounded when converted to a float.
local function bint_tocomparable(x, y)
  if getmetatable(x) == bint and type(y) ~= 'string' then
    local n, neg = 0.0, bint_isneg(x)
    if y > -2.0^(BINT_BITS-1) and y < 2.0^(BINT_BITS-1) then
      x = neg and -x or x
      for i=BINT_SIZE,1,-1 do
        n = n * (BINT_WORDMAX + 1) + x[i]
      end
    end
    return neg and -n or n
  end
  return bint_tonumber(x)
end

--- Check if numbers are equal considering bints.
-- @param x A bint or lua number to compare.
-- @param y A bint or lua number to compare.
function bint.eq(x, y)
  local ix, iy = tobint(x) or bint_fromfloat(x), tobint(y) or bint_fromfloat(y)
  if ix and iy then
    return ix == iy
  end
  return x == y
end
local bint_eq = bint.eq

--- Perform unsigned division and modulo operation between two integers considering bints.
-- This is effectively the same of @{bint.udiv} and @{bint.umod}.
-- @param x The numerator, must be a bint or a lua integer.
-- @param y The denominator, must be a bint or a lua integer.
-- @return The quotient following the remainder, both bints.
-- @raise Asserts on attempt to divide by zero
-- or if inputs are not convertible to integers.
-- @see bint.udiv
-- @see bint.umod
function bint.udivmod(x, y)
  local nume = bint_new(x)
  local deno = bint_assert_convert(y)
  local numesize, denosize = getsize(nume), getsize(deno)
  local top = deno[denosize]
  if denosize == 1 and top < BINT_WORDMSB then
    -- can do single word division (optimization)
    assert(top ~= 0, 'attempt to divide by zero')
    local rema = 0
    for i=numesize,1,-1 do
      local carry = (rema << BINT_WORDBITS) | nume[i]
      nume[i] = carry // top
      rema = carry % top
    end
    return nume, bint_fromuinteger(rema)
  end
  -- find by how much to shift words so the leading bits of the denominator are one bit short of two words
  local shift = BINT_WORDBITS + 1
  while top < BINT_WORDMSB do
    top, shift = top << 1, shift - 1
  end
  -- shift1 can be -1, lua shifts by negative amounts to the other side
  local shift1, shift2 = BINT_WORDBITS - shift, 2*BINT_WORDBITS - shift
  -- round the leading bits up to a single word (high), and keep by how much they were increased (frac),
  -- in units of 1/2^wordbits and rounded down, this way quotients are never overestimated
  local lead = (deno[denosize-2] or 0) >> shift | (deno[denosize-1] or 0) << shift1 | deno[denosize] << shift2
  local high, frac = (lead >> BINT_WORDBITS) + 1, BINT_WORDMAX - (lead & BINT_WORDMAX)
  local quot = bint_zero()
  local wordmax, nbits = BINT_WORDMAX, BINT_WORDBITS -- locals are faster than upvalues
  -- compute one word of the quotient at a time, from the left
  for j=numesize-denosize,0,-1 do
    local last = math_min(denosize + j + 1, numesize)
    -- read the leading bits of the numerator at the same position
    local k = denosize + j
    local n = (nume[k-1] or 0) >> shift | nume[k] << shift1 | (nume[k+1] or 0) << shift2
    -- estimate the quotient word, then refine it with what was lost by the rounding
    local q = n // high
    q = q + (n % high + ((q * frac) >> BINT_WORDBITS)) // high
    repeat
      if q > 0 then
        -- subtract q times the denominator, adding its complement so there are no negative numbers
        local carry = q
        for i=j+1,last do
          carry = carry + nume[i] + q * (wordmax - deno[i-j])
          nume[i] = carry & wordmax
          carry = carry >> nbits
        end
        quot[j+1] = quot[j+1] + q
      end
      -- subtract once more in the rare case the estimate was one less than the exact word
      q = 1
      for i=last,j+1,-1 do
        local a, b = nume[i], deno[i-j]
        if a ~= b then
          q = a > b and 1 or 0
          break
        end
      end
    until q == 0
  end
  -- the remaining numerator is the remainder
  return quot, nume
end
local bint_udivmod = bint.udivmod

--- Perform unsigned division between two integers considering bints.
-- @param x The numerator, must be a bint or a lua integer.
-- @param y The denominator, must be a bint or a lua integer.
-- @return The quotient, a bint.
-- @raise Asserts on attempt to divide by zero
-- or if inputs are not convertible to integers.
function bint.udiv(x, y)
  return (bint_udivmod(x, y))
end

--- Perform unsigned integer modulo operation between two integers considering bints.
-- @param x The numerator, must be a bint or a lua integer.
-- @param y The denominator, must be a bint or a lua integer.
-- @return The remainder, a bint.
-- @raise Asserts on attempt to divide by zero
-- or if the inputs are not convertible to integers.
function bint.umod(x, y)
  local _, rema = bint_udivmod(x, y)
  return rema
end
local bint_umod = bint.umod

--- Perform integer truncate division and modulo operation between two numbers considering bints.
-- This is effectively the same of @{bint.tdiv} and @{bint.tmod}.
-- @param x The numerator, a bint or lua number.
-- @param y The denominator, a bint or lua number.
-- @return The quotient following the remainder, both bint or lua number.
-- @raise Asserts on attempt to divide an integer by zero or on division overflow.
-- @see bint.tdiv
-- @see bint.tmod
function bint.tdivmod(x, y)
  x, y = bint_parse(x), bint_parse(y)
  local ax, ay = bint_abs(x), bint_abs(y)
  local ix, iy = tobint(ax), tobint(ay)
  local quot, rema
  if ix and iy then
    assert(not (bint_eq(x, BINT_MININTEGER) and bint_isminusone(y)), 'division overflow')
    quot, rema = bint_udivmod(ix, iy)
  else
    -- take absolutes as floats, because the absolute of a minimum integer wraps around
    ax, ay = math_abs(bint_tonumber(x) + 0.0), math_abs(bint_tonumber(y) + 0.0)
    quot, rema = ax // ay, ax % ay
  end
  local isxneg, isyneg = bint_isneg(x), bint_isneg(y)
  if isxneg ~= isyneg then
    quot = -quot
  end
  if isxneg then
    rema = -rema
  end
  return quot, rema
end
local bint_tdivmod = bint.tdivmod

--- Perform truncate division between two numbers considering bints.
-- Truncate division is a division that rounds the quotient towards zero.
-- @param x The numerator, a bint or lua number.
-- @param y The denominator, a bint or lua number.
-- @return The quotient, a bint or lua number.
-- @raise Asserts on attempt to divide an integer by zero or on division overflow.
function bint.tdiv(x, y)
  return (bint_tdivmod(x, y))
end

--- Perform integer truncate modulo operation between two numbers considering bints.
-- The operation is defined as the remainder of the truncate division
-- (division that rounds the quotient towards zero).
-- @param x The numerator, a bint or lua number.
-- @param y The denominator, a bint or lua number.
-- @return The remainder, a bint or lua number.
-- @raise Asserts on attempt to divide an integer by zero or on division overflow.
function bint.tmod(x, y)
  local _, rema = bint_tdivmod(x, y)
  return rema
end

--- Perform integer floor division and modulo operation between two numbers considering bints.
-- This is effectively the same of @{bint.__idiv} and @{bint.__mod}.
-- @param x The numerator, a bint or lua number.
-- @param y The denominator, a bint or lua number.
-- @return The quotient following the remainder, both bint or lua number.
-- @raise Asserts on attempt to divide an integer by zero.
-- @see bint.__idiv
-- @see bint.__mod
function bint.idivmod(x, y)
  local ix, iy = tobint(x), tobint(y)
  if ix and iy then
    local isnumeneg = ix[BINT_SIZE] & BINT_WORDMSB ~= 0
    local isdenoneg = iy[BINT_SIZE] & BINT_WORDMSB ~= 0
    local quot, rema = bint_udivmod(isnumeneg and -ix or ix, isdenoneg and -iy or iy)
    if isnumeneg then
      rema:_unm()
    end
    if isnumeneg ~= isdenoneg then
      quot:_unm()
      -- round quotient towards minus infinity
      if not rema:iszero() then
        quot:_dec()
        rema:_add(iy)
      end
    end
    return quot, rema
  end
  local nx, ny = bint_tonumber(x), bint_tonumber(y)
  return nx // ny, nx % ny
end
local bint_idivmod = bint.idivmod

--- Perform floor division between two numbers considering bints.
-- Floor division is a division that rounds the quotient towards minus infinity,
-- resulting in the floor of the division of its operands.
-- @param x The numerator, a bint or lua number.
-- @param y The denominator, a bint or lua number.
-- @return The quotient, a bint or lua number.
-- @raise Asserts on attempt to divide an integer by zero.
function bint.__idiv(x, y)
  local ix, iy = tobint(x), tobint(y)
  if ix and iy then
    local isnumeneg = ix[BINT_SIZE] & BINT_WORDMSB ~= 0
    local isdenoneg = iy[BINT_SIZE] & BINT_WORDMSB ~= 0
    local quot, rema = bint_udivmod(isnumeneg and -ix or ix, isdenoneg and -iy or iy)
    if isnumeneg ~= isdenoneg then
      quot:_unm()
      -- round quotient towards minus infinity
      if not rema:iszero() then
        quot:_dec()
      end
    end
    return quot
  end
  return bint_tonumber(x) // bint_tonumber(y)
end

--- Perform division between two numbers considering bints.
-- This always casts inputs to floats, for integer division only use @{bint.__idiv}.
-- @param x The numerator, a bint or lua number.
-- @param y The denominator, a bint or lua number.
-- @return The quotient, a lua number.
function bint.__div(x, y)
  return bint_tonumber(x) / bint_tonumber(y)
end

--- Perform integer floor modulo operation between two numbers considering bints.
-- The operation is defined as the remainder of the floor division
-- (division that rounds the quotient towards minus infinity).
-- @param x The numerator, a bint or lua number.
-- @param y The denominator, a bint or lua number.
-- @return The remainder, a bint or lua number.
-- @raise Asserts on attempt to divide an integer by zero.
function bint.__mod(x, y)
  local _, rema = bint_idivmod(x, y)
  return rema
end

--- Perform integer power between two integers considering bints.
-- If y is negative then pow is performed as an unsigned integer.
-- @param x The base, an integer.
-- @param y The exponent, an integer.
-- @return The result of the pow operation, a bint.
-- @raise Asserts in case inputs are not convertible to integers.
-- @see bint.__pow
-- @see bint.upowmod
function bint.ipow(x, y)
  x, y = bint_new(x),  bint_new(y)
  -- compute exponentiation by squaring, from the highest bit of the exponent
  local z -- nil means one
  for i=getsize(y)*BINT_WORDBITS-1,0,-1 do
    z = z and z * z
    if (y[i // BINT_WORDBITS + 1] >> (i % BINT_WORDBITS)) & 1 == 1 then
      z = z and z * x or x
    end
  end
  return z or bint_one()
end

--- Perform integer power between two unsigned integers over a modulus considering bints.
-- @param x The base, an integer.
-- @param y The exponent, an integer.
-- @param m The modulus, an integer.
-- @return The result of the pow operation, a bint.
-- @raise Asserts in case inputs are not convertible to integers.
-- @see bint.__pow
-- @see bint.ipow
function bint.upowmod(x, y, m)
  m = bint_assert_convert(m)
  x, y = bint_new(x),  bint_new(y)
  if m:isone() then
    return bint_zero()
  end
  if bint.ult(bint_one() << (BINT_BITS // 2), m) then
    -- intermediate products could wrap around, compute using twice the bits
    local wide = newmodule(BINT_BITS * 2, BINT_WORDBITS)
    local wx, wy, wm = wide.zero(), wide.zero(), wide.zero()
    for i=1,BINT_SIZE do
      wx[i], wy[i], wm[i] = x[i], y[i], m[i]
    end
    -- the result is less than the modulus, thus its high words are zeros
    return setmetatable(table_move(wide.upowmod(wx, wy, wm), 1, BINT_SIZE, 1, {}), bint)
  end
  x = bint_umod(x, m)
  -- use 4 bits of large exponents at a time, because it needs fewer multiplications
  local nbits = getsize(y) * BINT_WORDBITS > 64 and BINT_WORDBITS % 4 == 0 and 4 or 1
  local mask = (1 << nbits) - 1
  local pows = {x} -- small powers of x
  for i=2,mask do
    pows[i] = bint_umod(pows[i-1] * x, m)
  end
  -- compute exponentiation by squaring, from the highest digit of the exponent
  local z -- nil means one
  for i=getsize(y)*BINT_WORDBITS-nbits,0,-nbits do
    if z then
      for _=1,nbits do
        z = bint_umod(z * z, m)
      end
    end
    local digit = (y[i // BINT_WORDBITS + 1] >> (i % BINT_WORDBITS)) & mask
    if digit ~= 0 then
      z = z and bint_umod(z * pows[digit], m) or pows[digit]
    end
  end
  return z or bint_one()
end

--- Perform numeric power between two numbers considering bints.
-- This always casts inputs to floats, for integer power only use @{bint.ipow}.
-- @param x The base, a bint or lua number.
-- @param y The exponent, a bint or lua number.
-- @return The result of the pow operation, a lua number.
-- @see bint.ipow
function bint.__pow(x, y)
  return bint_tonumber(x) ^ bint_tonumber(y)
end

--- Bitwise left shift integers considering bints.
-- @param x An integer to perform the bitwise shift.
-- @param y An integer with the number of bits to shift.
-- @return The result of shift operation, a bint.
-- @raise Asserts in case inputs are not convertible to integers.
function bint.__shl(x, y)
  x, y = bint_assert_convert(x), bint_assert_tointeger(y)
  if y < 0 and y > -BINT_BITS then
    return x >> -y
  end
  local z = bint_zero()
  if y >= 0 and y < BINT_BITS then
    -- split into words and bits to shift
    local n, wordmax = y // BINT_WORDBITS, BINT_WORDMAX
    y = y % BINT_WORDBITS
    if y == 0 then -- only whole words
      for i=n+1,BINT_SIZE do -- table.move is slower, because it may compare x with z when moving up
        z[i] = x[i-n]
      end
      return z
    end
    local wordbitsmy = BINT_WORDBITS - y
    local low = 0 -- bits coming from the previous word
    for i=n+1,BINT_SIZE do
      local a = x[i-n]
      z[i] = (a << y | low) & wordmax
      low = a >> wordbitsmy
    end
  end
  return z
end

--- Bitwise right shift integers considering bints.
-- @param x An integer to perform the bitwise shift.
-- @param y An integer with the number of bits to shift.
-- @return The result of shift operation, a bint.
-- @raise Asserts in case inputs are not convertible to integers.
function bint.__shr(x, y)
  x, y = bint_assert_convert(x), bint_assert_tointeger(y)
  if y < 0 and y > -BINT_BITS then
    return x << -y
  end
  local z = bint_zero()
  if y >= 0 and y < BINT_BITS then
    -- split into words and bits to shift
    local n, wordmax = y // BINT_WORDBITS, BINT_WORDMAX
    y = y % BINT_WORDBITS
    if y == 0 then -- only whole words
      return table_move(x, n + 1, BINT_SIZE, 1, z)
    end
    local wordbitsmy = BINT_WORDBITS - y
    local high = 0 -- bits coming from the next word
    for i=BINT_SIZE,n+1,-1 do
      local a = x[i]
      z[i-n] = (a >> y | high) & wordmax
      high = a << wordbitsmy
    end
  end
  return z
end

--- Bitwise AND bints (in-place).
-- @param y An integer to perform bitwise AND.
-- @raise Asserts in case inputs are not convertible to integers.
function bint:_band(y)
  y = bint_assert_convert(y)
  for i=1,BINT_SIZE do
    self[i] = self[i] & y[i]
  end
  return self
end

--- Bitwise AND two integers considering bints.
-- @param x An integer to perform bitwise AND.
-- @param y An integer to perform bitwise AND.
-- @raise Asserts in case inputs are not convertible to integers.
function bint.__band(x, y)
  return bint_new(x):_band(y)
end

--- Bitwise OR bints (in-place).
-- @param y An integer to perform bitwise OR.
-- @raise Asserts in case inputs are not convertible to integers.
function bint:_bor(y)
  y = bint_assert_convert(y)
  for i=1,BINT_SIZE do
    self[i] = self[i] | y[i]
  end
  return self
end

--- Bitwise OR two integers considering bints.
-- @param x An integer to perform bitwise OR.
-- @param y An integer to perform bitwise OR.
-- @raise Asserts in case inputs are not convertible to integers.
function bint.__bor(x, y)
  return bint_new(x):_bor(y)
end

--- Bitwise XOR bints (in-place).
-- @param y An integer to perform bitwise XOR.
-- @raise Asserts in case inputs are not convertible to integers.
function bint:_bxor(y)
  y = bint_assert_convert(y)
  for i=1,BINT_SIZE do
    self[i] = self[i] ~ y[i]
  end
  return self
end

--- Bitwise XOR two integers considering bints.
-- @param x An integer to perform bitwise XOR.
-- @param y An integer to perform bitwise XOR.
-- @raise Asserts in case inputs are not convertible to integers.
function bint.__bxor(x, y)
  return bint_new(x):_bxor(y)
end

--- Bitwise NOT a bint (in-place).
function bint:_bnot()
  for i=1,BINT_SIZE do
    self[i] = self[i] ~ BINT_WORDMAX
  end
  return self
end

--- Bitwise NOT a bint.
-- @param x A bint to perform bitwise NOT.
function bint.__bnot(x)
  local y = bint_zero()
  for i=1,BINT_SIZE do
    y[i] = x[i] ~ BINT_WORDMAX
  end
  return y
end

--- Negate a bint (in-place). This effectively applies two's complements.
function bint:_unm()
  return self:_bnot():_inc()
end

--- Negate a bint. This effectively applies two's complements.
-- @param x A bint to perform negation.
function bint.__unm(x)
  return (~x):_inc()
end

--- Compare if integer x is less than y considering bints (unsigned version).
-- @param x Left integer to compare.
-- @param y Right integer to compare.
-- @raise Asserts in case inputs are not convertible to integers.
-- @see bint.__lt
function bint.ult(x, y)
  x, y = bint_assert_convert(x), bint_assert_convert(y)
  for i=BINT_SIZE,1,-1 do
    local a, b = x[i], y[i]
    if a ~= b then
      return a < b
    end
  end
  return false
end

--- Compare if bint x is less or equal than y considering bints (unsigned version).
-- @param x Left integer to compare.
-- @param y Right integer to compare.
-- @raise Asserts in case inputs are not convertible to integers.
-- @see bint.__le
function bint.ule(x, y)
  x, y = bint_assert_convert(x), bint_assert_convert(y)
  for i=BINT_SIZE,1,-1 do
    local a, b = x[i], y[i]
    if a ~= b then
      return a < b
    end
  end
  return true
end

--- Compare if number x is less than y considering bints and signs.
-- @param x Left value to compare, a bint or lua number.
-- @param y Right value to compare, a bint or lua number.
-- @see bint.ult
function bint.__lt(x, y)
  local ix, iy = tobint(x) or bint_fromfloat(x), tobint(y) or bint_fromfloat(y)
  if ix and iy then
    -- flip the sign bits, so negatives order before positives
    local xhigh, yhigh = ix[BINT_SIZE] ~ BINT_WORDMSB, iy[BINT_SIZE] ~ BINT_WORDMSB
    if xhigh ~= yhigh then
      return xhigh < yhigh
    end
    for i=BINT_SIZE-1,1,-1 do
      local a, b = ix[i], iy[i]
      if a ~= b then
        return a < b
      end
    end
    return false
  end
  return bint_tocomparable(ix or x, y) < bint_tocomparable(iy or y, x)
end

--- Compare if number x is less or equal than y considering bints and signs.
-- @param x Left value to compare, a bint or lua number.
-- @param y Right value to compare, a bint or lua number.
-- @see bint.ule
function bint.__le(x, y)
  local ix, iy = tobint(x) or bint_fromfloat(x), tobint(y) or bint_fromfloat(y)
  if ix and iy then
    -- flip the sign bits, so negatives order before positives
    local xhigh, yhigh = ix[BINT_SIZE] ~ BINT_WORDMSB, iy[BINT_SIZE] ~ BINT_WORDMSB
    if xhigh ~= yhigh then
      return xhigh < yhigh
    end
    for i=BINT_SIZE-1,1,-1 do
      local a, b = ix[i], iy[i]
      if a ~= b then
        return a < b
      end
    end
    return true
  end
  return bint_tocomparable(ix or x, y) <= bint_tocomparable(iy or y, x)
end

--- Convert a bint to a string on base 10.
-- @see bint.tobase
function bint:__tostring()
  return self:tobase(10)
end

--- Concatenate a bint with a string, a number or another bint, bints are converted to base 10.
-- @param x Left value to concatenate.
-- @param y Right value to concatenate.
-- @raise An error is thrown in case the other value cannot be concatenated.
-- @see bint.__tostring
function bint.__concat(x, y)
  -- convert only bints, so lua still raises errors for invalid values such as nil
  if getmetatable(x) == bint then
    x = tostring(x)
  end
  if getmetatable(y) == bint then
    y = tostring(y)
  end
  return x .. y
end

-- Allow creating bints by calling bint itself
setmetatable(bint, {
  __call = function(_, x)
    return bint_new(x)
  end
})

BINT_MATHMININTEGER, BINT_MATHMAXINTEGER = bint_new(math.mininteger), bint_new(math.maxinteger)
BINT_MININTEGER = bint.mininteger()
memo[memoindex] = bint

return bint

end

return newmodule

--[[
The MIT License (MIT)

Copyright (c) 2020-2026 Eduardo Bart (https://github.com/edubart)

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
]]
