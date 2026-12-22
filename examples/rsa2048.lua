-- Simple RSA-2048 cryptosystem example, using the Chinese Remainder Theorem (CRT) for fast decryption
-- See https://en.wikipedia.org/wiki/RSA_(cryptosystem)
-- This is textbook RSA for demo purposes, real applications must use a padding scheme like OAEP!

-- Numbers have up to 2048 bits, use an extra word so they are never interpreted as negative
local bint = require 'bint'(2048 + 64)

local function gcd(a, b)
  while not bint.iszero(b) do
    a, b = b, bint.umod(a, b)
  end
  return a
end

local function lcm(a, b)
  return bint.abs(a * b) // gcd(a, b)
end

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

-- 1. Choose two distinct primes of 1024 bits (generated with OpenSSL, never use them for real!)
local p = bint('0xf72e49a2f3958db1e5110942879ddbedb39c7b5aef5cdaa6810301851ccc948db0cc7115da12371dedcc14781c366c3d\z
    999c0e0f972790a6e3c93bfab5fde496810b273163439b5d3ed2e42ac61ee160377fd7fe17b9fa2aa2a01a7ed8f1ff26\z
    78b39232b7dad91f641725ff2c980339f30b9c4f49c12db5eff3de6cd3642699')
local q = bint('0xde26716a6dbd23b57fa74260b9aa5ffd95fdc7fef20370f9d452302502593b96f720ed02b02565392c85baed177f89d1\z
    a052212a3caaf2b3cf3d17135c951bc35b13b838c53bdd28775f2386fc4286ff52b5b141531ac16fe18f6ce683adfcd4\z
    2a93b491dca05149bb690a51ff01aaa240f5aac59deaa2b616c73b6c96bafed5')
print('p = 0x' .. p:tobase(16))
print('q = 0x' .. q:tobase(16))

-- 2. Compute n = p * q
local n = p * q
print('n = 0x' .. n:tobase(16))
assert((n >> 2047):isone()) -- must have exactly 2048 bits

-- 3. Compute Carmichael's totient, it works like Euler's totient (p - 1) * (q - 1), but is smaller
local lambda_n = lcm(p - 1, q - 1)

-- 4. Choose any number e that 1 < e < lambda_n and is coprime to lambda_n
local e = bint(65537)
print('e = ' .. tostring(e))

-- 5. Compute d, the modular multiplicative inverse
local d = modinv(e, lambda_n)
print('d = 0x' .. d:tobase(16))

-- 6. Precompute the CRT parameters
local d_p = d % (p - 1)
local d_q = d % (q - 1)
local q_inv = modinv(q, p)

-- The public key is (n, e), implement the encrypt function
local function encrypt(msg)
  return bint.upowmod(msg, e, n)
end

-- The private key is (p, q, d_p, d_q, q_inv), implement the decrypt function.
-- This gives the same result as upowmod(msg, d, n), but it is a few times faster,
-- because it works with numbers of half the size.
local function decrypt(msg)
  local m_p = bint.upowmod(msg, d_p, p)
  local m_q = bint.upowmod(msg, d_q, q)
  local h = (q_inv * ((m_p - m_q) % p)) % p
  return m_q + h * q
end

-- Test encrypt and decrypt
print('Message encryption test:')
local msg = 'Hello world!'
print('Message: '..msg)
local x = bint.frombe(msg)
assert(#msg <= 256 and x < n) -- must fit in 2048 bits and be less than n
print('x = 0x' .. x:tobase(16))
local c = encrypt(x)
print('c = 0x' .. c:tobase(16))
assert(c == bint('0x219b312a380048a4949416c03f3e708b68243cd997ce52a754b19092ad4e2c07a7cbefe0e128f8752addeb66dda4f7ca\z
    62d3bdb0f193dc3b5f71c1dc4587abd7421d5b3f4ec4d887482b5e528702a67cd9541d585e0e78bc0aaa7a5e0610e3a7\z
    abf6f5f47fdc793dce6843322bb69391e1f8d803a5f97aeeb966cb85784ad69ba8043f2b5741f7e157b9f617cc2004a4\z
    71dc2d3d51d3adaee231d6e6acf133aec24580a37f2045cdd3be35f5ae611f78246e5627b8a8b4aac7465bb39e806e80\z
    6f521e17312288b89282f03db7bc552ec532fb3ec2c128afef91f8d157207201be2131e9bf7b13299bf7ca96a9dcad3a\z
    e0d193bd525a7c092ac3936a84dadceb'))
local m = decrypt(c)
print('m = 0x' .. m:tobase(16))
assert(m == x)
local decoded = m:tobe(true)
print('Decoded: '..decoded)
assert(decoded == msg)
print('success!')
