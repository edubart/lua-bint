local function luainteger_bitsize()
  local n, i = -1, 0
  repeat
    n, i = n >> 16, i + 16
  until n==0
  return i
end

local function test(bits, wordbits)
  local bint = require 'bint'(bits, wordbits)
  local luabits = luainteger_bitsize()
  local bytes = bits // 8

  local function assert_eq(a, b)
    if a ~= b then --luacov:disable
      local msg = string.format(
        "assertion failed:\n  expected '%s' of type '%s',\n  but got '%s' of type '%s'",
        b, type(b), a, type(a))
      error(msg)
    end --luacov:enable
  end

  local function assert_eqf(a, b)
    assert(bint.abs(a - b) <= 1e-6, 'assertion failed')
  end

  do -- conversion failures return exactly one value, a nil
    local function assert_nil(...)
      assert(select('#', ...) == 1 and (...) == nil)
    end
    for _,name in ipairs{'fromuinteger', 'frominteger', 'frombase', 'fromstring', 'tobint', 'parse',
                         'touinteger', 'tointeger', 'tonumber', 'tobase', 'trunc'} do
      assert_nil(bint[name]('invalid'))
      assert_nil(bint[name]({}))
    end
    for _,name in ipairs{'fromuinteger', 'frominteger', 'tobint', 'touinteger', 'tointeger', 'tobase'} do
      assert_nil(bint[name](1.5))
    end
    assert_nil(bint.frombase('invalid text that is not small', 10))
    assert_nil(bint.frombase('99999999999999999999z', 10))
    assert_nil(bint.frombase('1', 37))
    assert_nil(bint.tobase(1, 37))
    assert_nil(bint.trunc(2.0^64))
  end

  do --utils
    assert(bint(-2):iszero() == false)
    assert(bint(-1):iszero() == false)
    assert(bint(0):iszero() == true)
    assert(bint(1):iszero() == false)
    assert(bint(2):iszero() == false)
    assert(bint.iszero(0) == true)

    assert(bint(-2):isone() == false)
    assert(bint(-1):isone() == false)
    assert(bint(0):isone() == false)
    assert(bint(1):isone() == true)
    assert(bint(2):isone() == false)
    assert(bint(1 | (1 << 31)):isone() == false)
    assert(bint.isone(1) == true)

    assert(bint(-1):isminusone() == true)
    assert(bint(-2):isminusone() == false)
    assert(bint(1):isminusone() == false)
    assert(bint(0):isminusone() == false)
    assert(bint(2):isminusone() == false)
    assert(bint.isminusone(-1) == true)

    assert(bint(-1):isneg() == true)
    assert(bint(-2):isneg() == true)
    assert(bint(0):isneg() == false)
    assert(bint(1):isneg() == false)
    assert(bint(2):isneg() == false)
    assert(bint.isneg(-1) == true)

    assert(bint(-1):ispos() == false)
    assert(bint(-2):ispos() == false)
    assert(bint(0):ispos() == false)
    assert(bint(1):ispos() == true)
    assert(bint(2):ispos() == true)
    assert(bint.ispos(1) == true)

    assert(bint(-2):iseven() == true)
    assert(bint(-1):iseven() == false)
    assert(bint(0):iseven() == true)
    assert(bint(1):iseven() == false)
    assert(bint(2):iseven() == true)
    assert(bint(3):iseven() == false)
    assert(bint.iseven(2) == true)
    assert(bint.iseven(-2) == true)

    assert(bint(-2):isodd() == false)
    assert(bint(-1):isodd() == true)
    assert(bint(0):isodd() == false)
    assert(bint(1):isodd() == true)
    assert(bint(2):isodd() == false)
    assert(bint(3):isodd() == true)
    assert(bint.isodd(1) == true)
    assert(bint.isodd(-1) == true)

    assert(bint.eq(1, 1) == true)
    assert(bint.eq(1, 0) == false)
    assert(bint.eq(1.5, 1.5) == true)
    assert(bint.eq(1.5, 1) == false)
    assert(bint.eq(1.5, 2.5) == false)

    assert(bint(1) < 1.5 == true)
    assert(bint(1) <= 1.5 ==  true)
    assert(bint(1) <= 1e20 == true)

    assert(bint.isbint(1) == false)
    assert(bint.isbint(bint(1)) == true)
    assert(bint.isintegral(1) == true)
    assert(bint.isintegral(bint(1)) == true)
    assert(bint.isnumeric(1) == true)
    assert(bint.isnumeric(1.5) == true)
    assert(bint.isnumeric(bint(1)) == true)
    assert(bint.type(1) == 'integer')
    assert(bint.type(1.5) == 'float')
    assert(bint.type(bint(1)) == 'bint')

    assert(tostring(bint.frombase('9223372036854775807')) == '9223372036854775807')
    assert(tostring(bint.frombase('-9223372036854775808')) == '-9223372036854775808')
    assert(bint.frombase('AAAAAAAAAAAAAAAAAAA') == nil)
    assert(bint.frombase('ff', '16') == bint(255) and bint(255):tobase('16') == 'ff')
    assert(bint.frombase('10', false) == bint(10) and bint(10):tobase(false) == '10')
    for _,base in ipairs{true, 'a', '2.5', 0.0/0.0, math.huge} do
      assert(bint.frombase('10', base) == nil and bint(10):tobase(base) == nil)
    end
    assert(bint.frombase('ABCDEFABCDEFABCDEFABCDEF', 16) == bint.frombase('abcdefabcdefabcdefabcdef', 16))
    assert(bint.frombase('AAAAAAAAAAAAAAAAAAA_') == nil)
    assert(bint(9592924) .. '_MyString' == '9592924_MyString')
    assert('MyString_' .. bint(9592924) == 'MyString_9592924')
    assert('MyString_' .. bint(9592924) .. "_MyString" == 'MyString_9592924_MyString')
    assert(bint(12) .. bint(-34) == '12-34')
    assert(bint(12) .. 34 == '1234')
    assert(12 .. bint(34) == '1234')
    assert(bint.mininteger() .. '' == tostring(bint.mininteger()))
    assert(not pcall(function() return bint(1) .. nil end))
    assert(not pcall(function() return nil .. bint(1) end))
    assert(not pcall(function() return bint(1) .. {} end))
    assert(not pcall(function() return bint(1) .. true end))
    assert(bint.fromstring(1) == nil)
    assert(bint.eq(bint.fromstring('0xff'), 0xff))
    assert(bint.eq(bint.fromstring('+0xff'), 0xff))
    assert(bint.eq(bint.fromstring('-0xff'), -0xff))
    assert(bint.eq(bint.fromstring('0b10100'), 0x14))
    assert(bint.eq(bint.fromstring('0b0'), 0))
    assert(bint.eq(bint.fromstring('0b1'), 1))
    assert(bint.eq(bint.fromstring('-0b1'), -1))
    assert(bint.eq(bint.fromstring('+0b1'), 1))
    assert(bint.eq(bint.fromstring('0'), 0))
    assert(bint.eq(bint.fromstring('-1'), -1))
    assert(bint.eq(bint.fromstring('1234'), 1234))
    do -- surrounding spaces are ignored, like lua does
      assert_eq(bint.fromstring(' 1 '), bint(1))
      assert_eq(bint.fromstring(' \t\n\v\f\r-0xff\r\n'), bint(-0xff))
      assert_eq(bint.fromstring(' +0b101 '), bint(5))
      for _,s in ipairs{'', ' ', '-', '1 2', '- 1', '0x 1', '0x', '1\0', '1.0 ', '1e1', '_1'} do
        assert_eq(bint.fromstring(s), nil)
      end
      assert_eq(bint(math.maxinteger) + ' 1 ', bint(math.maxinteger) + 1)
      assert_eq(' 2 ' * bint(math.maxinteger), bint(math.maxinteger) * 2)
      assert_eq(bint(7) // ' 2 ', bint(3))
      assert_eq(bint.parse(' 5 '), bint(5))
      assert(bint.eq(5, ' 5 ') and bint(5) <= ' 5 ' and bint(5) >= ' 5 ')
    end

    assert(bint.fromle('\x00') == bint.zero())
    assert(bint.fromle('\x01') == bint.one())
    assert(bint.fromle('\x01\x02\x03') == bint.frombase('030201', 16))
    assert(bint.fromle(string.rep('\x00', bytes)) == bint.zero())
    assert(bint.fromle(string.rep('\x01', bytes)) == bint.frombase(string.rep('01', bytes), 16))
    assert(bint.fromle(string.rep('\x01', bytes+32)) == bint.frombase(string.rep('01', bytes), 16))
    assert(bint.fromle(string.rep('\xff', bytes)) == bint.frombase(string.rep('ff', bytes), 16))
    assert(bint.fromle(string.rep('\xff', bytes+32)) == bint.frombase(string.rep('ff', bytes), 16))

    assert(bint.frombe('\x00') == bint.zero())
    assert(bint.frombe('\x01') == bint.one())
    assert(bint.frombe('\x03\x02\x01') == bint.frombase('030201', 16))
    assert(bint.frombe(string.rep('\x00', bytes)) == bint.zero())
    assert(bint.frombe(string.rep('\x01', bytes)) == bint.frombase(string.rep('01', bytes), 16))
    assert(bint.frombe(string.rep('\x01', bytes+32)) == bint.frombase(string.rep('01', bytes), 16))
    assert(bint.frombe(string.rep('\xff', bytes)) == bint.frombase(string.rep('ff', bytes), 16))
    assert(bint.frombe(string.rep('\xff', bytes+32)) == bint.frombase(string.rep('ff', bytes), 16))

    if bits == 160 then
      local x = bint.new('0x4340ac4FcdFC5eF8d34930C96BBac2Af1301DF40')
      local x_be = '\x43\x40\xac\x4F\xcd\xFC\x5e\xF8\xd3\x49\x30\xC9\x6B\xBa\xc2\xAf\x13\x01\xDF\x40'
      assert(bint.frombe(bint.tobe(x)) == x)
      assert(bint.fromle(bint.tole(x)) == x)
      assert(bint.tobe(bint.frombe(x_be)) == x_be)
      assert(bint.tole(bint.fromle(x_be:reverse())) == x_be:reverse())
    end

    assert(bint.tole(0) == string.rep('\x00', bytes))
    assert(bint.tole(0, true) == '\x00')
    assert(bint.tole(1) == '\x01'..string.rep('\x00', bytes-1))
    assert(bint.tole(1, true) == '\x01')
    assert(bint.tole(0x010203) == '\x03\x02\x01'..string.rep('\x00', bytes-3))
    assert(bint.tole(0x010203, true) == '\x03\x02\x01')
    assert(bint.tole(-1) == string.rep('\xff', bytes))
    assert(bint.tole(-1, true) == string.rep('\xff', bytes))
    assert(bint.tole(bint.mininteger(), true) == string.rep('\x00', bytes-1)..'\x80')
    assert(bint.tole(0x01000200, true) == '\x00\x02\x00\x01')

    assert(bint.tobe(0) == string.rep('\x00', bytes))
    assert(bint.tobe(0, true) == '\x00')
    assert(bint.tobe(1) == string.rep('\x00', bytes-1)..'\x01')
    assert(bint.tobe(1, true) == '\x01')
    assert(bint.tobe(0x010203) == string.rep('\x00', bytes-3)..'\x01\x02\x03')
    assert(bint.tobe(0x010203, true) == '\x01\x02\x03')
    assert(bint.tobe(-1) == string.rep('\xff', bytes))
    assert(bint.tobe(-1, true) == string.rep('\xff', bytes))

    assert((bint.maxinteger() + 1) == bint.mininteger())
    assert((bint.mininteger() - 1) == bint.maxinteger())

    assert(bint.max(bint(1), bint(2)) == bint(2))
    assert(bint.max(bint(1), 2) == bint(2))
    assert(bint.max(bint(1), 2.5) == 2.5)
    assert(bint.max(1.5, bint(2)) == bint(2))

    assert(bint.min(bint(3), bint(2)) == bint(2))
    assert(bint.min(bint(3), 2) == bint(2))
    assert(bint.min(bint(3), 2.5) == 2.5)
    assert(bint.min(3.5, bint(2)) == bint(2))

    do -- max/min return a new reference
      local x = bint(5)
      bint.max(x, 2.5):_inc()
      bint.min(x, 9.5):_inc()
      assert(x == bint(5))
    end

    -- eq is consistent with le for floats outside lua integer range
    if bits <= 128 then
      assert(bint.eq(bint.mininteger(), -2.0^(bits-1)) == true)
      assert(bint.eq(-2.0^(bits-1), bint.mininteger()) == true)
      assert(bint.eq(bint.mininteger(), 2.0^(bits-1)) == false)
      assert(bint.eq(bint.maxinteger(), 2.0^(bits-1)) == false)
      assert(bint.maxinteger() < 2.0^(bits-1) and (2.0^(bits-1) <= bint.maxinteger()) == false)
    end
    assert(bint.eq(bint(1), 0.0/0.0) == false)
    assert(bint.eq(bint(1), nil) == false)
    assert(bint.eq(nil, bint(1)) == false)
    assert(bint.eq('a', 'b') == false)
    assert(bint.eq('0b1', nil) == false)
    assert(bint.eq('0b1', 'a') == false)

    -- comparisons with floats are exact
    for _,s in ipairs{1, -1} do
      local e = math.min(bits-2, 100)
      local f, i = s * 2.0^e, s * (bint(1) << e)
      assert(bint.eq(i, f) and i <= f and i >= f and (i < f) == false and (i > f) == false)
      assert(not bint.eq(i+1, f) and i+1 > f and f < i+1 and (i+1 <= f) == false and (f >= i+1) == false)
      assert(not bint.eq(i-1, f) and i-1 < f and f > i-1 and (i-1 >= f) == false and (f <= i-1) == false)
    end

    for _,e in ipairs{32, 52, 62} do -- the fraction is preserved only when the float has enough precision
      local i, f = (bint(1) << e) + 1, 2.0^e + 0.5
      assert(i > f and (i <= f) == false and bint.max(i, f) == i)
      assert(-i < -f and (-i >= -f) == false and bint.min(-i, -f) == -i)
    end
    if bits > 64 then -- strings that are not convertible to a bint are compared as lua numbers
      local x = bint(1) << (bits-2)
      for _,s in ipairs{'1e20', (' %d '):format(math.maxinteger)} do
        assert(x > s and (x <= s) == false and bint.max(s, x) == x)
      end
      for _,s in ipairs{'-1e20', (' %d '):format(math.mininteger)} do
        assert(-x < s and (-x >= s) == false and bint.min(s, -x) == -x)
      end
      x = (bint(1) << 64) + 1
      assert(x <= '18446744073709551617.5' and (x > '18446744073709551617.5') == false)
      assert(x <= ' 18446744073709551617 ' and x >= ' 18446744073709551617 ')
    end

    -- bwrap expects an integer number of bits
    assert(not pcall(bint.bwrap, 1, bits + 0.5))
    assert(bint.bwrap(-1, bint.maxinteger()) == bint(-1))

    -- new asserts on values not convertible to a bint
    assert(not pcall(bint.new, true))
    assert(not pcall(bint.new, {}))
    assert(not pcall(bint.new, require 'bint'(bits*2, wordbits)(1)))

    do -- values of other types or bints of other sizes are never equal
      local x, y = bint(1), require 'bint'(bits*2, wordbits)(1)
      assert(x ~= y and y ~= x)
      assert(x ~= y + (y << bits) and y + (y << bits) ~= x)
      local t = {}
      for i=1,#x do t[i] = x[i] end
      assert(x ~= t and t ~= x)
    end

    -- no extra fields after converting from bytes
    assert(#bint.fromle('\x01') == #bint.one())
    assert(#bint.frombe('\x01') == #bint.one())
    assert(#bint.one() == bits // (wordbits or #string.pack('j', 0) * 4)) -- word size is preserved

    if bits > 96 then
      assert((bint(1) << 96):tonumber() > 1e28)
      assert((-(bint(1) << 96)):tonumber() < -1e28)
    end
  end

  do -- number conversion
    local function test_num2num(x)
      assert_eq(bint(x):tointeger(), x)
      assert_eq(bint.new(x):tointeger(), x)
      assert_eq(bint.tobint(x):tointeger(), x)
      assert_eq(bint.fromuinteger(x):tointeger(), x)
      assert_eq(bint.new(bint(x)):tointeger(), x)
      assert_eq(bint.tobint(bint(x)):tointeger(), x)
      assert_eq(bint.new(tostring(x)):tointeger(), x)
      assert_eq(bint.tobint(tostring(x)):tointeger(), x)
      assert_eq(bint.tointeger(x), x)
      assert_eq(bint.tointeger(bint(x)), x)
      assert_eq(bint.tointeger(x), x)
      assert_eq(bint.tointeger(x * 1.0), x)
      assert_eq(bint.tointeger(bint(x)), x)
      assert_eq(bint.zero():_assign(x):tointeger(), x)
    end
    local function test_num2hex(x)
      assert_eq(bint(x):tobase(16), ('%x'):format(x))
    end
    local function test_num2dec(x)
      assert_eq(tostring(bint(x)), ('%d'):format(x))
    end
    local function test_num2oct(x)
      assert_eq(bint(x):tobase(8), ('%o'):format(x))
    end
    local function test_str2num(x)
      assert_eq(bint.frombase(tostring(x)):tointeger(), x)
    end
    local function test_ops(x)
      test_num2num(x)
      test_num2num(-x)
      test_num2hex(x)
      test_num2oct(x)
      if bits == luabits then
        test_num2hex(-x)
        test_num2oct(-x)
      end
      test_num2dec(x)
      test_num2dec(-x)
      test_str2num(x)
      test_str2num(-x)
    end
    assert_eq(bint.frominteger(nil), nil)
    assert_eq(bint.fromuinteger(nil), nil)

    assert_eq(bint.frombase(nil), nil)
    assert_eq(bint.frombase('ff', 10), nil)
    assert_eq(bint.frombase('x', 37), nil)
    assert_eq(bint.frombase('', 10), nil)
    assert_eq(bint.frombase('1', 2.5), nil)
    -- surrounding spaces are ignored, for short and long strings
    assert_eq(bint.frombase(' 12'), bint(12))
    assert_eq(bint.frombase('12\n'), bint(12))
    assert_eq(bint.frombase(' \t\n\v\f\r-ff \t\n\v\f\r', 16), bint(-0xff))
    assert_eq(bint.frombase(' '..('1'):rep(30)), bint.frombase(('1'):rep(30)))
    assert_eq(bint.frombase((' '):rep(100)..'-7'..(' '):rep(100)), bint(-7))
    for _,s in ipairs{'1 2', '- 1', ' ', '1\0', '\0001', ' +', '1 -'} do
      assert_eq(bint.frombase(s), nil)
      assert_eq(bint.frombase((' '):rep(100)..s), nil)
      assert_eq(bint.frombase(('1'):rep(100)..s..'!'), nil)
    end
    assert_eq(bint.frombase(('2'):rep(60), 7.0), bint.frombase(('2'):rep(60), 7))

    assert(not pcall(bint.floor, 2.0^64))
    assert(not pcall(bint.ceil, 2.0^64))
    assert_eq(bint.trunc(2.0^64), nil)
    assert_eq(bint.trunc(nil), nil)
    assert_eq(bint.trunc(1.5):tointeger(), 1)
    assert_eq(bint.trunc(-1.5):tointeger(), -1)
    assert_eq(bint.trunc(bint(1)), bint(1))

    assert_eq(bint.tonumber(1), 1)
    assert_eq(bint.tonumber(bint(1)), 1)

    assert_eq(bint.tointeger(1.0/0.0), nil)
    assert_eq(bint.tointeger(-1.0/0.0), nil)
    assert_eq(bint.tointeger(0.0/0.0), nil)
    assert_eq(bint.tointeger(1.5), nil)
    assert_eq(bint.tointeger(1), 1)
    assert_eq(bint.tointeger(bint(1)), 1)
    assert_eq(bint.tointeger(bint(math.mininteger)), math.mininteger)
    assert_eq(bint.tointeger(bint(math.maxinteger)), math.maxinteger)

    assert_eq(bint.touinteger(1.5), nil)
    assert_eq(bint.touinteger(1), 1)
    assert_eq(bint.touinteger(bint(1)), 1)

    assert_eq(bint.tobint(nil), nil)
    assert_eq(bint.tobint(1), bint(1))
    assert_eq(bint.tobint(1.5), nil)

    assert_eq(bint.parse(1), bint(1))
    assert_eq(bint.parse(1.5), 1.5)

    assert_eq(bint.tobase(math.mininteger, 10), tostring(math.mininteger))
    assert_eq(bint.tobase(math.maxinteger, 10), tostring(math.maxinteger))
    assert_eq(bint.tobase(1, 10), '1')
    assert_eq(bint.tobase(8, 7), '11')
    assert_eq(bint.tobase(1, 37), nil)
    assert_eq(bint.tobase(1.5, 10), nil)
    assert_eq(bint.tobase(5, 2.5), nil)
    assert_eq(bint.tobase(bint.maxinteger(), 7.0), bint.tobase(bint.maxinteger(), 7))
    assert_eq(bint.tobase(0xff, 16, true), 'ff')
    assert_eq(bint.tobase(-0xff, 16, false), '-ff')
    if bits == 64 then
      assert_eq(bint.tobase(-1, 16, true), 'ffffffffffffffff')
      assert_eq(bint.tobase(-2, 16, true), 'fffffffffffffffe')
    elseif bits == 128 then
      assert_eq(bint.tobase('-1', 16, true), ('f'):rep(32))
    end

    test_ops(0)
    test_ops(1)
    if luabits >= 64 then
      test_ops(0xfffffffffe)
      test_ops(0x123456789abc)
    end
    test_ops(0xfffffff)
    test_ops(0xfffffff)
    test_ops(0xf505c2)
    test_ops(0x9f735a)
    test_ops(0xcf7810)
    test_ops(0xbbc55f)
  end

  do -- add/sub/mul/band/bor/bxor/eq/lt/le
    local function test_add(x, y)
      assert_eq((bint(x) + bint(y)):tointeger(), x + y)
      assert_eq((bint(x):_add(y)):tointeger(), x + y)
      assert_eq(bint(x) + (y+0.5), x + (y+0.5))
    end
    local function test_sub(x, y)
      assert_eq((bint(x) - bint(y)):tointeger(), x - y)
      assert_eq((bint(x):_sub(y)):tointeger(), x - y)
      assert_eq(bint(x) - (y+0.5), x - (y+0.5))
    end
    local function test_mul(x, y)
      assert_eq((bint(x) * bint(y)):tointeger(), x * y)
      assert_eq(bint(x) * (y+0.5), x * (y+0.5))
    end
    local function test_band(x, y)
      assert_eq((bint(x) & bint(y)):tointeger(), x & y)
    end
    local function test_bor(x, y)
      assert_eq((bint(x) | bint(y)):tointeger(), x | y)
    end
    local function test_bxor(x, y)
      assert_eq((bint(x) ~ bint(y)):tointeger(), x ~ y)
    end
    local function test_eq(x, y)
      assert_eq(bint(x) == bint(y), x == y)
    end
    local function test_lt(x, y)
      assert_eq(bint(x) < bint(y), x < y)
    end
    local function test_ult(x, y)
      assert_eq(bint.ult(bint(x), bint(y)), math.ult(x, y))
    end
    local function test_le(x, y)
      assert_eq(bint(x) <= bint(y), x <= y)
    end
    local function test_ule(x, y)
      assert_eq(bint.ule(bint(x), bint(y)), x == y or math.ult(x, y))
    end
    local function test_ops2(x, y)
      test_add(x, y)
      test_sub(x, y) test_sub(y, x)
      test_mul(x, y) test_mul(y, x)
      test_band(x, y)
      test_bor(x, y)
      test_bxor(x, y)
      test_eq(x, y) test_eq(y, x) test_eq(x, x) test_eq(y, y)
      test_lt(x, y) test_lt(y, x) test_lt(x, x) test_lt(y, y)
      test_ult(x, y) test_ult(y, x) test_ult(x, x) test_ult(y, y)
      test_le(x, y) test_le(y, x) test_le(x, x) test_le(y, y)
      test_ule(x, y) test_ule(y, x) test_ule(x, x) test_ule(y, y)
    end
    local function test_ops(x, y)
      test_ops2(x, y)
      test_ops2(-x, y)
      test_ops2(-x, -y)
      test_ops2(x, -y)
    end
    test_ops(0, 0)
    test_ops(1, 1)
    test_ops(1, 2)
    test_ops(80, 20)
    test_ops(18, 22)
    test_ops(12, 8)
    test_ops(100080, 20)
    test_ops(18, 559022)
    test_ops(2000000000, 2000000000)
    test_ops(0x00ffff, 1)
    test_ops(0x00ffff00, 0x00000100)
    test_ops(1000001, 1000000)
    test_ops(42, 0)
    test_ops(101, 100)
    test_ops(242, 42)
    test_ops(1042, 0)
    test_ops(101010101, 101010100)
    test_ops(0x010000, 1)
    test_ops(0xf505c2, 0x0fffe0)
    test_ops(0x9f735a, 0x65ffb5)
    test_ops(0xcf7810, 0x04ff34)
    test_ops(0xbbc55f, 0x4eff76)
    test_ops(0x100000, 1)
    test_ops(0x010000, 1)
    test_ops(0xb5beb4, 0x01ffc4)
    test_ops(0x707655, 0x50ffa8)
    test_ops(0xf0a990, 0x1cffd1)
    test_ops(0x010203, 0x1020)
    test_ops(42, 0)
    test_ops(42, 1)
    test_ops(42, 2)
    test_ops(42, 10)
    test_ops(42, 100)
    test_ops(420, 1000)
    test_ops(200, 8)
    test_ops(2, 256)
    test_ops(500, 2)
    test_ops(500000, 2)
    test_ops(500, 500)
    test_ops(1000000000, 2)
    test_ops(2, 1000000000)
    test_ops(1000000000, 4)
    test_ops(0xfffffffe, 0xffffffff)
    test_ops(0xffffffff, 0xffffffff)
    test_ops(0xffffffff, 0x10000)
    test_ops(0xffffffff, 0x1000)
    test_ops(0xffffffff, 0x100)
    test_ops(0xffffffff, 1)
    test_ops(1000000, 1000)
    test_ops(1000000, 10000)
    test_ops(1000000, 100000)
    test_ops(1000000, 1000000)
    test_ops(1000000, 10000000)
    test_ops(0xffffffff, 0x005500aa)
    test_ops(7, 3)
    test_ops(0xffffffff, 0)
    test_ops(0, 0xffffffff)
    test_ops(0xffffffff, 0xffffffff)
    test_ops(0xffffffff, 0)
    test_ops(0, 0xffffffff)
    test_ops(0x00000000, 0xffffffff)
    test_ops(0x55555555, 0xaaaaaaaa)
    test_ops(0xffffffff, 0xffffffff)
    test_ops(4, 3)
  end

  do --shl/shr
    local function test_shl(x, y)
      assert_eq((bint(x) << y):tointeger(), x << y)
    end
    local function test_shr(x, y)
      assert_eq((bint(x) >> y):tointeger(), x >> y)
    end
    local function test_brol(x, y)
      y = y % 64
      assert_eq(bint(x):brol(y):tointeger(), (x << y) | (x >> (64 - y)))
    end
    local function test_bror(x, y)
      y = y % 64
      assert_eq(bint(x):bror(y):tointeger(), (x >> y) | (x << (64 - y)))
    end
    local function test_shlone(x)
      assert_eq(bint(x):_shlone():tointeger(), x << 1)
    end
    local function test_shrone(x)
      assert_eq(bint(x):_shrone():tointeger(), x >> 1)
    end
    local function test_bwrap(x, y)
      assert_eq(bint.bwrap(x, y):tointeger(), x & ((1 << math.max(y, 0))-1))
    end
    local function test_ops(x, y)
      test_shl(x, y) test_shl(x, -y)
      test_shr(x, y) test_shr(x, -y)
      test_bwrap(x, y) test_bwrap(x, -y) test_bwrap(-x, y)
      test_shlone(x) test_shlone(y)
      test_shrone(x) test_shrone(y)
      if bits == 64 then
        test_brol(x, y)
        test_bror(x, y)
      end
    end
    test_ops(math.maxinteger, 1)
    test_ops(math.maxinteger, math.maxinteger)
    if bits == 64 then
      test_ops(-1, 0)
      test_ops(-1, 1)
      test_ops(math.mininteger, 1)
    end
    test_ops(0, 0)
    test_ops(1, 0)
    test_ops(1, 1)
    test_ops(1, 2)
    test_ops(1, 3)
    test_ops(1, 4)
    test_ops(1, 5)
    test_ops(1, 6)
    test_ops(1, 7)
    test_ops(1, 8)
    test_ops(1, 9)
    test_ops(1, 10)
    test_ops(1, 11)
    test_ops(1, 12)
    test_ops(1, 13)
    test_ops(1, 14)
    test_ops(1, 15)
    test_ops(1, 16)
    test_ops(1, 17)
    test_ops(1, 18)
    test_ops(1, 19)
    test_ops(1, 20)
    test_ops(1, 64)
    test_ops(1, 100)
    test_ops(0xdd, 0x18)
    test_ops(0x68, 0x02)
    test_ops(0xf6, 1)
    test_ops(0x1a, 1)
    test_ops(0xb0, 1)
    test_ops(0xba, 1)
    test_ops(0x10, 3)
    test_ops(0xe8, 4)
    test_ops(0x37, 4)
    test_ops(0xa0, 7)
    test_ops(0xa0, 100)
    test_ops(      1,  0)
    test_ops(      2,  1)
    test_ops(      4,  2)
    test_ops(      8,  3)
    test_ops(     16,  4)
    test_ops(     32,  5)
    test_ops(     64,  6)
    test_ops(    128,  7)
    test_ops(    256,  8)
    test_ops(    512,  9)
    test_ops(   1024, 10)
    test_ops(   2048, 11)
    test_ops(   4096, 12)
    test_ops(   8192, 13)
    test_ops(  16384, 14)
    test_ops(  32768, 15)
    test_ops(  65536, 16)
    test_ops( 131072, 17)
    test_ops( 262144, 18)
    test_ops( 524288, 19)
    test_ops(1048576, 20)
    test_ops(1048576, 100)
    assert_eq(bint(1) << math.mininteger, bint(0))
    assert_eq(bint(1) >> math.mininteger, bint(0))
    assert_eq(bint.brol(1, math.mininteger), bint(1) << (math.mininteger % bits))
    assert_eq(bint.bror(1, math.mininteger), bint(1) << (-(math.mininteger % bits) % bits))
    assert_eq(bint.brol(1, -1), bint.mininteger())
    assert_eq(bint.bror(1, 1), bint.mininteger())
    assert_eq(bint.brol(bint.mininteger(), 1), bint(1))
    assert_eq(bint.bror(bint.mininteger(), -1), bint(1))

    -- rotations wrap around the number of bits
    for _,y in ipairs{bits, -bits, 2*bits, -2*bits} do
      assert_eq(bint.brol(3, y), bint(3))
      assert_eq(bint.bror(3, y), bint(3))
      assert_eq(bint.brol(bint.mininteger(), y+1), bint(1))
      assert_eq(bint.bror(1, y+1), bint.mininteger())
    end
    assert_eq(bint.brol(1, bint.mininteger()), bint(1) << (bint.mininteger() % bits))
    assert_eq(bint.bror(1, bint.mininteger()), bint(1) << (-(bint.mininteger() % bits) % bits))

    -- rotations assert on counts without integer representation
    for _,y in ipairs{0.5, -1e-20, 2.0^64, '100000000000000000001'} do
      assert(not pcall(bint.brol, 1, y))
      assert(not pcall(bint.bror, 1, y))
    end

    do -- rotations return a new reference
      local x = bint(5)
      bint.brol(x, 0):_inc()
      bint.bror(x, 0):_inc()
      assert_eq(x, bint(5))
    end

    -- shifts by a bint do not wrap around the shift count
    for _,y in ipairs{bint.maxinteger(), bint.mininteger(), bint(math.maxinteger),
                      bint(math.mininteger), bint(bits), bint(-bits)} do
      assert_eq(bint(7) << y, bint(0))
      assert_eq(bint(7) >> y, bint(0))
    end
    assert_eq(bint(1) << bint(bits-1), bint.mininteger())
    assert_eq(bint(8) << bint(-3), bint(1))

    do -- shift by whole words
      local size = #bint(0)
      local step = bits//size
      assert_eq(bint.mininteger() >> (bits - step), bint(1) << (step - 1))
      assert_eq(bint(1) << (bits - step) >> (bits - step), bint(1))
      assert_eq(#(bint(-1) << step), size) -- no words are added
      assert_eq(#(bint(-1) >> step), size)
      assert_eq(#(bint(-1) << (bits + 1)), size)
      assert_eq(bint(-1) << 0, bint(-1))
      assert_eq(bint(-1) >> 0, bint(-1))
      local x = bint(1)
      assert(not rawequal(x << 0, x) and not rawequal(x >> 0, x)) -- always a new reference
    end
  end

  do -- operands are never modified
    for _,name in ipairs{'inc', 'dec', 'abs', 'floor', 'ceil', 'trunc', 'bwrap', 'brol', 'bror', 'max', 'min', 'tobase',
                         'udivmod', 'tdivmod', 'idivmod', 'ipow', '__add', '__sub', '__mul', '__idiv', '__mod', '__unm',
                         '__shl', '__shr', '__band', '__bor', '__bxor', '__bnot', '__lt', '__le', '__eq'} do
      local x, y = bint(-255), bint(15)
      bint[name](x, y)
      assert_eq(x, bint(-255))
      assert_eq(y, bint(15))
    end
  end

  do -- pow
    local function test_ipow(x, y)
      assert_eq(bint.ipow(x, y):tointeger(), math.floor(x ^ y))
      assert_eq(bint.ipow(x, y):tointeger(), math.floor(x ^ y))
    end
    local function test_pow(x, y)
      assert_eq(bint(x) ^ bint(y), x ^ y)
      assert_eq(bint(x) ^ bint(y), x ^ y)
    end
    local function test_ops(x, y)
      test_ipow(x, y)
      test_ipow(-x, y)
      test_pow(x, y)
      test_pow(-x, y)
      test_pow(x, -y)
      test_pow(-x, -y)
    end
    test_ops(0, 0)
    test_ops(0, 1)
    test_ops(0, 2)
    test_ops(0, 15)
    test_ops(1, 0)
    test_ops(1, 1)
    test_ops(1, 2)
    test_ops(1, 15)
    test_ops(2, 0)
    test_ops(2, 1)
    test_ops(2, 2)
    test_ops(2, 15)
    test_ops(7, 4)
    test_ops(7, 11)
  end

  do --bnot/unm
    local function test_bnot(x)
      assert_eq((~bint(x)):tointeger(), ~x)
      assert_eq((~ ~bint(x)):tointeger(), x)
    end
    local function test_unm(x)
      assert_eq((-bint(x)):tointeger(), -x)
      assert_eq((- -bint(x)):tointeger(), x)
    end
    local function test_inc(x)
      assert_eq(bint(x):inc():tointeger(), x + 1)
      assert_eq(bint.inc(x + 0.5), x + 1.5)
    end
    local function test_dec(x)
      assert_eq(bint(x):dec():tointeger(), x - 1)
      assert_eq(bint.dec(x - 0.5), x - 1.5)
    end
    local function test_abs(x)
      assert_eq(bint(x):abs():tointeger(), math.abs(x))
      assert_eq(bint.abs(x + 0.5), math.abs(x + 0.5))
    end
    local function test_floor(x)
      assert_eq(bint(x):floor():tointeger(), math.floor(x))
      assert_eq(bint.floor(x + 0.5):tointeger(), math.floor(x + 0.5))
    end
    local function test_ceil(x)
      assert_eq(bint(x):ceil():tointeger(), math.ceil(x))
      assert_eq(bint.ceil(x + 0.5):tointeger(), math.ceil(x + 0.5))
    end
    local function test_ops(x)
      test_bnot(x) test_bnot(-x)
      test_unm(x) test_unm(-x)
      test_inc(x) test_inc(-x)
      test_dec(x) test_dec(-x)
      test_abs(x) test_abs(-x)
      test_floor(x) test_floor(-x)
      test_ceil(x) test_ceil(-x)
    end
    test_ops(0)
    test_ops(1)
    test_ops(2)
    test_ops(15)
    test_ops(16)
    test_ops(17)
    test_ops(0xffffffff)
    test_ops(0xfffffffe)
    test_ops(0xf505c2)
    test_ops(0x9f735a)
    test_ops(0xcf7810)
    test_ops(0xbbc55f)
  end

  do -- idiv/mod
    local function test_udiv(x, y)
      assert_eq(bint.udiv(x, y):tointeger(), x // y)
    end
    local function test_div(x, y)
      assert_eq(bint(x) / bint(y), x / y)
      assert_eq(bint(x) / (y+0.5), x / (y+0.5))
    end
    local function test_idiv(x, y)
      assert_eq((bint(x) // bint(y)):tointeger(), x // y)
      assert_eq(bint(x) // (y+0.5), x // (y+0.5))
    end
    local function test_umod(x, y)
      assert_eq(bint.umod(x, y):tointeger(), x % y)
    end
    local function test_mod(x, y)
      assert_eq((bint(x) % bint(y)):tointeger(), x % y)
      assert_eq(bint(x) % (y+0.5), x % (y+0.5))
    end
    local function test_udivmod(x, y)
      local quot, rem = bint.udivmod(x, y)
      assert_eq(quot:tointeger(), x // y)
      assert_eq(rem:tointeger(), x % y)
    end
    local function test_idivmod(x, y)
      local quot, rem = bint.idivmod(x, y)
      assert_eq(quot:tointeger(), x // y)
      assert_eq(rem:tointeger(), x % y)
    end
    local function test_ops(x, y)
      test_udiv(x, y)
      test_idiv(x, y)
      test_idiv(x, -y)
      test_idiv(-x, -y)
      test_idiv(-x, y)
      test_idiv(y, y)
      test_idiv(-y, -y)
      test_div(x, y)
      test_div(x, -y)
      test_div(-x, -y)
      test_div(-x, y)
      test_div(y, y)
      test_div(-y, -y)
      test_umod(x, y)
      test_mod(x, y)
      test_mod(x, -y)
      test_mod(-x, y)
      test_mod(-x, -y)
      test_mod(y, y)
      test_mod(-y, -y)
      test_udivmod(x, y)
      test_idivmod(x, y)
    end
    test_ops(0xffffffff, 0xffffffff)
    test_ops(0xffffffff, 0x10000)
    test_ops(0xffffffff, 0x1000)
    test_ops(0xffffffff, 0x100)
    test_ops(1000000, 1000)
    test_ops(1000000, 10000)
    test_ops(1000000, 100000)
    test_ops(1000000, 1000000)
    test_ops(1000000, 10000000)
    test_ops(8, 3)
    test_ops(11, 7)
    test_ops(28, 7)
    test_ops(27, 7)
    test_ops(26, 7)
    test_ops(25, 7)
    test_ops(24, 7)
    test_ops(23, 7)
    test_ops(22, 7)
    test_ops(21, 7)
    test_ops(20, 7)
    test_ops(0, 12)
    test_ops(1, 16)
    test_ops(10, 1)
    test_ops(1024, 1000)
    test_ops(12345678, 16384)
    test_ops(0xffffff, 1234)
    test_ops(0xfffffff, 1)
    test_ops(0xfffffff, 0xef)
    test_ops(0xfffffff, 0x10000)
    test_ops(0xb36627, 0x0dff95)
    test_ops(0xe5a18e, 0x09ff82)
    test_ops(0x45edd0, 0x04ff1a)
    test_ops(0xe7a344, 0x71ffe8)
    test_ops(0xa3a9a1, 0x2ff44)
    test_ops(0xc128b2, 0x60ff61)
    test_ops(0xdc2254, 0x517fea)
    test_ops(0x769c99, 0x2cffda)
    test_ops(0xc19076, 0x31ffd4)
  end

  do -- __idiv returns only the quotient
    assert_eq(select('#', bint.__idiv(-7, 3)), 1)
  end

  do --tdivmod
    assert_eq(bint.tdiv( 7,  3  ):tointeger(),  2)
    assert_eq(bint.tdiv(-7,  3  ):tointeger(), -2)
    assert_eq(bint.tdiv( 7, -3  ):tointeger(), -2)
    assert_eq(bint.tdiv(-7, -3  ):tointeger(),  2)
    assert_eq(bint.tdiv( 6,  3  ):tointeger(),  2)
    assert_eq(bint.tdiv(-6,  3  ):tointeger(), -2)
    assert_eq(bint.tdiv( 6, -3  ):tointeger(), -2)
    assert_eq(bint.tdiv(-6, -3  ):tointeger(),  2)

    assert_eq(bint.tmod( 7,  3  ):tointeger(),  1)
    assert_eq(bint.tmod(-7,  3  ):tointeger(), -1)
    assert_eq(bint.tmod( 7, -3  ):tointeger(),  1)
    assert_eq(bint.tmod(-7, -3  ):tointeger(), -1)
    assert_eq(bint.tmod( 6,  3  ):tointeger(), 0)
    assert_eq(bint.tmod(-6,  3  ):tointeger(), 0)
    assert_eq(bint.tmod( 6, -3  ):tointeger(), 0)
    assert_eq(bint.tmod(-6, -3  ):tointeger(), 0)

    assert_eqf(bint.tdiv(7.5, 2.2), 3.0) assert_eqf(bint.tmod(7.5, 2.2), 0.9)
    assert_eqf(bint.tdiv(-7.5, 2.2), -3.0) assert_eqf(bint.tmod(-7.5, 2.2), -0.9)
    assert_eqf(bint.tdiv(7.5, -2.2), -3.0) assert_eqf(bint.tmod(7.5, -2.2), 0.9)
    assert_eqf(bint.tdiv(-7.5, -2.2), 3.0) assert_eqf(bint.tmod(-7.5, -2.2), -0.9)

    -- strings
    assert_eq(bint.tdiv('-10', 3):tointeger(), -3) assert_eq(bint.tmod('-10', 3):tointeger(), -1)
    assert_eq(bint.tdiv(10, '-3'):tointeger(), -3) assert_eq(bint.tmod(10, '-3'):tointeger(), 1)
    assert_eqf(bint.tdiv('-7.5', '2.2'), -3.0) assert_eqf(bint.tmod('-7.5', '2.2'), -0.9)
    assert(select(2, pcall(bint.tdiv, bint.mininteger(), '-1')):find('division overflow'))

    -- minimum integer mixed with floats
    if bits == 64 then
      local x, fx = bint.mininteger(), -2.0^63
      assert_eq(bint.tdiv(x, 2.5), -(-fx // 2.5))
      assert_eq(bint.tmod(x, 2.5), math.fmod(fx, 2.5))
      assert_eq(bint.tmod(2.5, x), 2.5)
    end
  end

  do -- upowmod with large exponents
    local x, m = bint(765432), bint(1000003)
    local alldigits = bint.frombase(('fedcba9876543210'):rep(bits // 64), 16)
    for _,y in ipairs{bint.maxinteger(), bint.mininteger(), bint(-1), alldigits, bint(1) << (bits // 2)} do
      local z = bint(1)
      for i=bits-1,0,-1 do -- one bit at a time
        z = (z * z) % m
        if ((y >> i) & 1):isone() then
          z = (z * x) % m
        end
      end
      assert_eq(bint.upowmod(x, y, m), z)
    end
  end

  do -- upowmod
    assert_eq(bint.upowmod(65, 17, 3233):tointeger(), 2790)
    assert_eq(bint.upowmod(2790, 413, 3233):tointeger(), 65)
    assert_eq(bint.upowmod(2790, 413, 1):tointeger(), 0)
    assert_eq(bint.upowmod(2790, 0, 1):tointeger(), 0)
    assert_eq(bint.upowmod(2790, 0, 3233):tointeger(), 1)

    -- arguments are validated even when the result does not depend on them
    assert(not pcall(bint.ipow, 1.5, 0))
    assert(not pcall(bint.upowmod, 1.5, 2, 1))
    assert(not pcall(bint.upowmod, 2, 1.5, 1))

    -- modulus using more than half of the bits
    local half = bint(1) << (bits // 2)
    for _,m in ipairs{half-1, half, half+1, bint.maxinteger(), bint.mininteger(), bint(-1)} do
      assert_eq(bint.upowmod(m-1, 2, m), bint(1))
      assert_eq(bint.upowmod(m-1, 3, m), m-1)
    end
  end

  do -- conversions of values longer than a lua integer and of every base
    local x, z = bint.maxinteger(), bint.zero()
    for base=2,36 do
      assert(bint.frombase(x:tobase(base), base) == x)
      assert(bint.frombase((-x):tobase(base, false), base) == -x)
      assert(bint.frombase(('0'):rep(bits)..'1', base) == bint.one())
      assert(bint.frombase(('1'):rep(bits)..'_', base) == nil)
    end
    assert(x:tointeger() == (bits > luabits and -1 or math.maxinteger))
    assert(bint.mininteger():tointeger() == (bits > luabits and 0 or math.mininteger))
    for _,n in ipairs{0, 1, -1, 255, -256, math.maxinteger, math.mininteger} do
      assert(bint.frominteger(n):tointeger() == n)
      assert(bint.fromuinteger(n):touinteger() == n)
    end
    z[1] = 1 -- new bints must not share words
    assert(bint.zero():iszero() and z:isone())
  end

  do -- comparisons around the sign boundary and against fractional floats
    local min, max = bint.mininteger(), bint.maxinteger()
    local sorted = {min, min + 1, bint(-2), bint(-1), bint(0), bint(1), max - 1, max}
    for i,a in ipairs(sorted) do
      for j,b in ipairs(sorted) do
        assert((a < b) == (i < j) and (a <= b) == (i <= j))
        assert(bint.eq(a, b) == (i == j))
      end
      assert((a < 0.5) == (i <= 5) and (a <= -1.5) == (i <= 3))
      assert((0.5 < a) == (i > 5) and (-1.5 <= a) == (i > 3))
      assert(a:ispos() == (i > 5))
    end
  end

  do -- bwrap, shifts and borrows across every word boundary
    local ones = bint(-1)
    for y=1,bits-1 do
      local x = bint.bwrap(ones, y)
      assert_eq(x, ones >> (bits - y))
      assert_eq(x, (bint(1) << y) - 1)
      assert_eq(-x, ones - x + 1)
      assert_eq(bint.bwrap(x << 1, y), x - 1)
      assert_eq((x + 1) >> y, bint(1))
      assert_eq((x + 1) >> 1, bint(1) << (y - 1))
      assert_eq((bint(1) << (y - 1)):_shlone():_shrone(), bint(1) << (y - 1))
    end
    assert_eq(ones, bint(-1)) -- must not change its argument
    assert(not rawequal(bint.bwrap(ones, bits), ones))
  end

  do -- mul carries, ipow and upowmod with small exponents
    local ones, half = bint(-1), (bint(1) << (bits // 2)) - 1
    assert_eq(ones * ones, bint(1))
    assert_eq(half * half, bint(1) - (bint(1) << (bits // 2 + 1))) -- (2^n-1)^2 modulo 2^(2n)
    assert_eq(#(ones * 5), #ones) -- no words are added
    for i=0,bits-1 do
      local p = bint(1) << i
      assert_eq(ones * p, -p)
      assert_eq(p * ones, -p)
      assert_eq(half * p, half << i)
      assert_eq(p * half, half << i)
    end
    local x = bint(5)
    assert_eq(bint.ipow(3, 255), bint.ipow(bint.ipow(3, 15), 17))
    for y,r in pairs{[0]=1, [1]=5, [2]=25, [3]=125} do
      assert_eq(bint.ipow(x, y), bint(r))
      assert_eq(bint.upowmod(x, y, 1000), bint(r))
      assert_eq(bint.upowmod(x + 1000, y, 1000), bint(r))
      assert(not rawequal(bint.ipow(x, y), x) and not rawequal(bint.upowmod(x, y, 1000), x))
    end
    assert_eq(x, bint(5))
  end

  do -- division of words close to their limits, where quotient digits are hard to estimate
    local ones, vals = bint(-1), {}
    for _,n in ipairs{1, wordbits or 32, (wordbits or 32)*2} do
      for _,s in ipairs{0, 1, (wordbits or 32)-1, wordbits or 32} do
        local x = ones >> (bits - n)
        for _,v in ipairs{x, x-1, x+1, ~x, x ~ (ones >> 1)} do
          vals[#vals+1] = v << s
          vals[#vals+1] = v >> s
        end
      end
    end
    for _,x in ipairs(vals) do
      for _,y in ipairs(vals) do
        if not y:iszero() then
          local q, r = bint.udivmod(x, y)
          assert(r:ult(y) and q * y + r == x)
          assert(q:iszero() or y:ule(bint.udiv(ones, q))) -- the product did not wrap around
          assert_eq(bint.udiv(x, y), q)
          assert_eq(bint.umod(x, y), r)
        end
      end
    end
  end

  do -- division where quotient words are maximum and the remainder is at its edges
    assert(bint.udiv('0x4a3a3dcadad2c1b5', 0xa7c6ff) == bint('0x714239dfff')) -- easy to overestimate
    for dbits=1,bits-1,7 do
      for _,d in ipairs{bint.one() << dbits, (bint.one() << dbits) - 1, (bint.one() << dbits) + 1} do
        local qmax = bint.udiv(bint(-1), d)
        for _,q in ipairs{qmax - 1, qmax >> 1} do
          for _,r in ipairs{bint.zero(), d - 1} do
            local quot, rema = bint.udivmod(q * d + r, d)
            assert(quot == q and rema == r)
          end
        end
      end
    end
  end
end

-- arguments are validated even when there is a memoized module
require 'bint'(256, 16)
assert(not pcall(require 'bint', 255, 80))
assert(select(2, pcall(require 'bint', 256, 0)):find('wordbits must be at least 8'))
assert(not pcall(require 'bint', 1 << (#string.pack('j', 0) * 8 - 2), 1 << (#string.pack('j', 0) * 8 - 2)))

-- arguments can be integral floats
assert(require 'bint'(192.0, 16.0).tole(1, true) == '\x01')
assert(math.type(require 'bint'(192, 16).bits) == 'integer')
assert(require 'bint'(320.0, 16.0).bror(1, math.maxinteger) == require 'bint'(320, 16).bror(1, math.maxinteger % 320))

test(64)
test(64, 16)
test(64, 8)
test(72, 8)
test(72, 9)
test(80, 10)
test(96, 12)
test(128)
test(160)
test(256)

do -- infinity is not equal to integers that overflow when converted to a float
  local bint = require 'bint'(2048)
  local min, max = bint.mininteger(), bint.maxinteger()
  assert(not bint.eq(max, math.huge) and max < math.huge and (math.huge <= max) == false)
  assert(not bint.eq(-math.huge, min) and min > -math.huge and -math.huge < min)
end

do -- trimming takes linear time, even with a long run of zeros below the highest byte
  local bint = require 'bint'(1 << 18, 8)
  local x = bint.mininteger()
  local start = os.clock()
  local s = bint.tole(x, true)
  assert(os.clock() - start < 0.5)
  assert(#s == (1 << 18) // 8 and bint.fromle(s) == x)
end

do -- upowmod with more words than the lua stack can hold
  local bint = require 'bint'(8 * 1000008, 8)
  assert(bint.upowmod(2, 1, bint.mininteger()) == bint(2))
end
