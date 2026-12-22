-- Compute the first 100 digits of Euler's number
-- See https://en.wikipedia.org/wiki/E_(mathematical_constant)

local bint = require 'bint'(512)

local digits = 100
local e = bint.zero()
local one = bint.ipow(10, digits+10)
local factorial = bint.one()
local i = 0
repeat
  local term = one // factorial
  e = e + term
  i = i + 1
  factorial = factorial * i
until term:iszero()
e = tostring(e)
e = e:sub(1,1) .. '.' .. e:sub(2, digits+1)
print(e)
assert(e == '2.7182818284590452353602874713526624977572470936999595749669676277240766303535475945713821785251664274')
