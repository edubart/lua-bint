-- Simple Elliptic Curve Cryptography of secp256k1 for encrypting/decrypting/signing messages
-- See https://en.bitcoin.it/wiki/Secp256k1

-- Products of two 256 bit numbers must fit, including the sign and a few carry bits
local bint = require 'bint'(544)

-- Returns modular multiplicative inverse x of a s.t. (a * x) % m == 1
local function modinv(a, m)
    local r, inv, s = bint(m), bint.one(), bint.zero()
    while not r:iszero() do
        local quo, rem = bint.idivmod(a, r)
        s, r, inv, a = inv - quo * s, rem, s, r
    end
    assert(a:isone(), 'no inverse')
    return inv % m
end

-- Curve prime number
local P = bint('0xfffffffffffffffffffffffffffffffffffffffffffffffffffffffefffffc2f')

-- Curve order
local N = bint('0xfffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141')

-- Curve parameters
local A = bint(0)
-- local B = bint(7)

-- Curve point class
local CurvePoint = setmetatable({_secp256k1 = true}, {__call = function(mt, a) return setmetatable(a, mt) end})
CurvePoint.__index = CurvePoint

-- Curve point at infinity
local O = CurvePoint{x=bint.zero(), y=math.huge}

-- Curve generator point
local G = CurvePoint{
    x = bint('0x79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798'),
    y = bint('0x483ada7726a3c4655da4fbfc0e1108a8fd17b448a68554199c47d08ffb10d4b8'),
}

-- Checks if points in the curve are equal.
function CurvePoint.__eq(a, b)
    return a.x == b.x and bint.eq(a.y, b.y)
end

-- Convert a curve point to a string.
function CurvePoint:__tostring()
    return string.format("{x=%s, y=%s}", self.x, self.y)
end

-- Add two points in the curve
function CurvePoint.__add(a, b)
    assert(a._secp256k1 and b._secp256k1, 'invalid params')
    -- handle special case of P + O = O + P = P
    if a == O then return b end
    if b == O then return a end
    -- handle special case of P + (-P) = O
    if a.x == b.x and a.y ~= b.y then return O end
    -- compute the "slope"
    local m
    if a.x == b.x then -- (a.y = b.y is guaranteed too per above check)
        m = ((3 * a.x:upowmod(2, P) + A) * modinv(2 * a.y, P) % P)
    else
        m = ((a.y - b.y) * modinv(a.x - b.x, P) % P)
    end
    -- compute the new point
    local x = (m*m - a.x - b.x) % P
    local y = (-(m*(x - a.x) + a.y)) % P
    return CurvePoint{x=x, y=y}
end

-- The functions below use Jacobian coordinates, where (x, y, z) represents the point (x/z^2, y/z^3),
-- and z is zero for the point at infinity. This way points can be added without computing a modular
-- inverse every time, which is by far the slowest operation.

-- Double a point in Jacobian coordinates.
local function jacobian_double(x, y, z)
    local yy = (y * y) % P
    local s = (4 * x * yy) % P
    local m = (3 * x * x) % P -- there is no A term, because it is zero for this curve
    local rx = (m*m - 2*s) % P
    local ry = (m*(s - rx) - 8*yy*yy) % P
    local rz = (2 * y * z) % P
    return rx, ry, rz
end

-- Add a point in Jacobian coordinates with the curve point p.
local function jacobian_add(x, y, z, p)
    -- handle special case of O + P = P
    if z:iszero() then return p.x, p.y, bint.one() end
    local zz = (z * z) % P
    local h = (p.x * zz - x) % P
    local r = (p.y * (zz * z % P) - y) % P
    if h:iszero() then -- both points have the same x
        -- handle special case of P + P
        if r:iszero() then return jacobian_double(x, y, z) end
        -- handle special case of P + (-P) = O
        return bint.one(), bint.one(), bint.zero()
    end
    local hh = (h * h) % P
    local hhh = (h * hh) % P
    local v = (x * hh) % P
    local rx = (r*r - hhh - 2*v) % P
    local ry = (r*(v - rx) - y*hhh) % P
    local rz = (z * h) % P
    return rx, ry, rz
end

-- Returns the digits of 2*n, from the lowest to the highest, using -1, 0 and 1 as binary digits.
-- They are the bits of 3*n minus the bits of n, this way only about 1/3 of the digits are not zero.
local function signed_digits(n)
    local a, b, digits = (3 * n):tobase(2), n:tobase(2), {}
    for i=1,#a do
        digits[i] = a:byte(-i) - (b:byte(-i) or 48)
    end
    return digits
end

-- Compute p*n + q*m, this is faster than two multiplications because the doublings are shared.
function CurvePoint.muladd(p, n, q, m)
    n, m = bint(n), bint(m)
    assert(not n:isneg() and not m:isneg() and p._secp256k1 and q._secp256k1, 'invalid params')
    -- handle special case of O*n = O
    if p == O then n = bint.zero() end
    if q == O then m = bint.zero() end
    local ndigits, mdigits = signed_digits(n), signed_digits(m)
    local ps = {[1] = p, [-1] = CurvePoint{x=p.x, y=P - p.y}}
    local qs = {[1] = q, [-1] = CurvePoint{x=q.x, y=P - q.y}}
    -- double and add, from the highest to the lowest digit (the first is always zero, because it is 2*n)
    local x, y, z = bint.one(), bint.one(), bint.zero()
    for i=math.max(#ndigits, #mdigits),2,-1 do
        x, y, z = jacobian_double(x, y, z)
        local a, b = ps[ndigits[i]], qs[mdigits[i]]
        if a then x, y, z = jacobian_add(x, y, z, a) end
        if b then x, y, z = jacobian_add(x, y, z, b) end
    end
    if z:iszero() then return O end
    -- convert back to a curve point, this is the only modular inverse needed
    local zinv = modinv(z, P)
    local zzinv = (zinv * zinv) % P
    return CurvePoint{x=(x * zzinv) % P, y=(y * (zzinv * zinv % P)) % P}
end

-- Multiply point p by scalar n.
function CurvePoint.__mul(p, n)
    return p:muladd(n, O, 0)
end

-- Checks if a point is on the curve, meaning if y^2 = x^3 + 7 holds true.
function CurvePoint:valid()
    if self == O then return true end
    local rem = (self.y:upowmod(2, P) - self.x:upowmod(3, P) - 7) % P
    return rem:iszero()
end


do -- Tests some curve operations
    assert(G:valid())
    assert(O:valid())
    assert((G+G):valid())
    assert(((G+G)+G):valid())
    assert((G+(G+G)):valid())
    assert((O+G):valid())
    assert((G+O):valid())
    assert((G*1):valid())
    assert((G*2):valid())
    assert((G*3):valid())
    assert(G*2 == G+G)
    assert(G*3 == G+G+G)
    local negG = CurvePoint{x=G.x, y=P-G.y}
    assert(G ~= negG)
    assert(G+negG == O)
end

do -- Test encrypt and decrypt
    -- Very simple XOR crypt (very insecure, but works for demo purposes, use a better cipher like AES!)
    local function xorcrypt(msg, shared_key)
        local xor_key = shared_key.x ~ shared_key.y
        return msg ~ xor_key
    end

    -- Encrypt message using the ephemeral private key and the receiver public key.
    local function encrypt(msg, ephemeral_private_key, public_key)
        return xorcrypt(msg, public_key * ephemeral_private_key)
    end

    -- Decrypt message using the ephemeral public key and the receiver private key.
    local function decrypt(msg, ephemeral_public_key, private_key)
        -- an invalid point could leak information about the private key
        assert(ephemeral_public_key ~= O and ephemeral_public_key:valid(), 'invalid ephemeral public key')
        return xorcrypt(msg, ephemeral_public_key * private_key)
    end

    print 'Message encryption test:'

    -- Choose a private key
    local private_key = bint.frombe('This is my private key, hide it!')
    print('private_key = ' .. tostring(private_key))

    -- Compute public key
    local public_key = G * private_key
    print('public_key = ' .. tostring(public_key))
    assert(public_key:valid())

    -- Choose an ephemeral private key (must be a secret random number, never reused for another message!)
    local ephemeral_private_key = bint.frombe('Ephemeral key random, hide it!')
    local ephemeral_public_key = G * ephemeral_private_key

    local message = 'Hello world!'
    local encrypted_message = encrypt(bint.frombe(message), ephemeral_private_key, public_key)
    print('Message: ' .. message)
    print('encrypted_message = 0x' .. encrypted_message:tobase(16))

    local decrypted_message = decrypt(encrypted_message, ephemeral_public_key, private_key)
    local decoded = decrypted_message:tobe(true)
    print('Decoded: ' .. decoded)
    assert(decoded == message)
end

do -- Test message signature using ECDSA (see https://en.wikipedia.org/wiki/Elliptic_Curve_Digital_Signature_Algorithm)
    print('Message signature test:')

    -- Simple hash for demo purposes (not very secure, use a better hash like SHA-256!)
    local function hash(msg)
        local k = bint('0x9ddfea08eb382d69')
        local mask = (bint.one() << 256) - 1
        local function mix(s, v)
            s = s ~ v
            for _=1,8 do
                s = (s * k) & mask; s = s ~ (s >> 47)
            end
            return s
        end
        local s = k
        for i=1,#msg,32 do -- mix chunks of 256 bits
            s = mix(s, bint.frombe(msg:sub(i, i+31)))
        end
        return mix(s, #msg)
    end

    -- Signs a message using the private key and a nonce.
    local function sign(message, nonce, private_key)
        local r = (G * nonce).x % N
        local s = (modinv(nonce, N) * ((hash(message) + r * private_key) % N)) % N
        assert(not r:iszero() and not s:iszero(), 'invalid nonce, choose another')
        return r, s
    end

    -- Verifies a message signature using the public key.
    local function verify(message, r, s, public_key)
        -- the public key must be a point on the curve other than infinity, otherwise signatures could be forged
        if public_key == O or not public_key:valid() then return false end
        -- signature values must be in the range [1, N-1], for the same reason
        if not (r:ispos() and r < N and s:ispos() and s < N) then return false end
        local s_inv = modinv(s, N)
        local u1 = (hash(message) * s_inv) % N
        local u2 = (r * s_inv) % N
        local point = G:muladd(u1, public_key, u2)
        return point ~= O and point.x % N == r
    end

    -- Choose a private key
    local private_key = bint.frombe('This is my private key, hide it!')
    print('private_key = ' .. tostring(private_key))

    -- Compute public key
    local public_key = G * private_key
    print('public_key = ' .. tostring(public_key))
    assert(public_key:valid())

    -- Choose a nonce (must be a secret random number, reusing it for another message reveals the private key!)
    local nonce = bint.frombe('Signature random, hide it!')

    local message = 'Hello world!'
    print('Message: ' .. message)

    -- Sign message
    local r, s = sign(message, nonce, private_key)
    print(string.format('signature = (%s, %s)', r, s))

    -- Verify message
    local ok = verify(message, r, s, public_key)
    print('Verification: ' .. tostring(ok))
    assert(ok == true)

    -- Verification must fail for any other message
    assert(verify('Hello w0rld!', r, s, public_key) == false)

    -- Verification must fail for an invalid public key
    assert(verify(message, (G * hash(message)).x % N, bint.one(), O) == false)
end

print('success!')
