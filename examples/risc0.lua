-- Verify that a program was executed correctly without executing it, using a proof made by RISC Zero
-- See https://dev.risczero.com
-- RISC Zero is a virtual machine that proves the execution of RISC-V programs. Its proofs can be compressed
-- to a Groth16 proof over the BN254 curve, which always has the same size and takes the same time to verify,
-- no matter if the program executed thousands or billions of instructions.

-- Sums of products of two 254 bit numbers must fit, including the sign and a few carry bits
local bint = require 'bint'(544)

-- Curve parameter, the field prime number and the curve order are defined from it
local X = bint('4965661367192848881')

-- Field prime number
local P = 36*X:ipow(4) + 36*X:ipow(3) + 24*X:ipow(2) + 6*X + 1

-- Raise to a positive integer, works with any number that can be multiplied.
local function pow(x, n)
    local r
    for bit in bint.tobase(n, 2):gmatch('.') do -- from the highest to the lowest bit
        if r then r = r * r end
        if bit == '1' then r = r and r * x or x end
    end
    return r
end

-- The field Fp2 has numbers a + b*u, where a and b are integers modulo P and u^2 = -1,
-- they work like complex numbers.
local Fp2 = {}
Fp2.__index = Fp2

-- Accepts bints, lua integers and strings, because the modulo by P converts them to bints.
local function fp2(a, b)
    return setmetatable({a=a % P, b=(b or 0) % P}, Fp2)
end

function Fp2.__eq(x, y) return x.a == y.a and x.b == y.b end
function Fp2.__add(x, y) return fp2(x.a + y.a, x.b + y.b) end
function Fp2.__sub(x, y) return fp2(x.a - y.a + P, x.b - y.b + P) end
function Fp2.__unm(x) return fp2(P - x.a, P - x.b) end
function Fp2.__mul(x, y)
    if math.type(x) then return fp2(x * y.a, x * y.b) end -- multiply by a lua integer
    return fp2(x.a*y.a - x.b*y.b, x.a*y.b + x.b*y.a)
end
function Fp2.conj(x) return fp2(x.a, P - x.b) end
function Fp2.inv(x)
    local n = bint.upowmod(x.a*x.a + x.b*x.b, P - 2, P)
    return fp2(x.a * n, -x.b * n)
end

local ZERO, ONE, W6 = fp2(0), fp2(1), fp2(9, 1)

-- The field Fp12 has polynomials c[1] + c[2]*w + ... + c[6]*w^5, where the coefficients are in Fp2
-- and w^6 = 9 + u. Results of pairings are in this field. When multiplying, missing coefficients are zero.
local Fp12 = {}
Fp12.__index = Fp12

local function fp12(c)
    return setmetatable(c, Fp12)
end

function Fp12.__mul(x, y)
    -- multiply the polynomials, reducing modulo P only at the end because it is the slowest operation
    local as, bs = {}, {}
    for k=1,12 do
        as[k], bs[k] = bint.zero(), bint.zero()
    end
    local square = rawequal(x, y)
    for i=1,6 do
        local p = x[i]
        for j=square and i or 1,6 do
            local q = y[j]
            if p and q then
                local a, b = as[i+j-1], bs[i+j-1]
                a:_add(p.a * q.a)
                a:_sub(p.b * q.b)
                b:_add(p.a * q.b)
                b:_add(p.b * q.a)
            end
            -- squares have all other products twice, compute them once with the double
            if square and i == j then p = p and 2 * p end
        end
    end
    -- replace w^6 with 9 + u
    local r = {}
    for k=1,6 do
        local a, b = as[k+6], bs[k+6]
        r[k] = fp2(as[k] + 9*a - b, bs[k] + 9*b + a)
    end
    return fp12(r)
end

-- Raise to P^6, this only negates the odd powers of w.
function Fp12.conj(x)
    return fp12{x[1], -x[2], x[3], -x[4], x[5], -x[6]}
end

-- Powers of w^(P-1), they are what is left when raising powers of w to P.
local FROBENIUS = {ONE, pow(W6, (P - 1) // 6)}
for i=3,6 do
    FROBENIUS[i] = FROBENIUS[i-1] * FROBENIUS[2]
end

-- Raise to P^n, this is very fast because (x + y)^P = x^P + y^P.
function Fp12.frobenius(x, n)
    for _=1,n do
        local r = {}
        for i=1,6 do
            r[i] = x[i]:conj() * FROBENIUS[i]
        end
        x = fp12(r)
    end
    return x
end

-- Returns the inverse, by multiplying x with others until only a Fp2 number is left.
function Fp12.inv(x)
    local y = x:conj()
    local z = (x * y):frobenius(2)
    y = y * z * z:frobenius(2)
    return y * fp12{(x * y)[1]:inv()}
end

function Fp12.isone(x)
    for i=1,6 do
        if x[i] ~= (i == 1 and ONE or ZERO) then return false end
    end
    return true
end

-- Curve point class, where (x, y, z) represents the point (x/z^2, y/z^3), and z is zero for the point at
-- infinity. This way points can be added without computing a modular inverse.
-- Coordinates are in Fp2, and there are two curves. Points of the first (called G1) use only integers
-- and are in y^2 = x^3 + 3, points of the second (called G2) are in y^2 = x^3 + 3/(9 + u).
local CurvePoint = setmetatable({}, {__call = function(mt, a) return setmetatable(a, mt) end})
CurvePoint.__index = CurvePoint

local B1 = 3 * ONE
local B2 = 3 * W6:inv()

local function g1(x, y)
    return CurvePoint{x=fp2(x), y=fp2(y), z=ONE}
end

local function g2(xa, xb, ya, yb)
    return CurvePoint{x=fp2(xa, xb), y=fp2(ya, yb), z=ONE}
end

-- Checks if points in the curve are equal.
function CurvePoint.__eq(p, q)
    local pzz, qzz = p.z * p.z, q.z * q.z
    return (p.z == ZERO) == (q.z == ZERO) and p.x*qzz == q.x*pzz and p.y*qzz*q.z == q.y*pzz*p.z
end

function CurvePoint.__unm(p)
    return CurvePoint{x=p.x, y=-p.y, z=p.z}
end

-- Double a point. The result also has m, where m/z is the slope of the line that is tangent to the point.
function CurvePoint:double()
    local yy = self.y * self.y
    local s = 4 * self.x * yy
    local m = 3 * self.x * self.x
    local x = m*m - 2*s
    return CurvePoint{x=x, y=m*(s - x) - 8*yy*yy, z=2*self.y*self.z, m=m}
end

-- Add two points in the same curve, where q must have z = 1.
-- The result also has m, where m/z is the slope of the line that crosses both points.
function CurvePoint.__add(p, q)
    assert(q.z == ONE, 'invalid params')
    -- handle special case of O + P = P
    if p.z == ZERO then return CurvePoint{x=q.x, y=q.y, z=ONE, m=ZERO} end
    local zz = p.z * p.z
    local h = q.x*zz - p.x
    local m = q.y*zz*p.z - p.y
    -- handle special case of P + P
    if h == ZERO and m == ZERO then return p:double() end
    local hh = h * h
    local hhh = h * hh
    local s = p.x * hh
    local x = m*m - hhh - 2*s
    return CurvePoint{x=x, y=m*(s - x) - p.y*hhh, z=p.z*h, m=m}
end

-- Compute ps[1]*ns[1] + ps[2]*ns[2] + ..., this is faster than many multiplications because the doublings
-- are shared. The resulting point has z = 1.
function CurvePoint.muladd(ps, ns)
    local r
    for i=253,0,-1 do
        if r then r = r:double() end
        for j,n in ipairs(ns) do
            if (n >> i):isodd() then r = r and r + ps[j] or ps[j] end
        end
    end
    local zinv = r.z:inv()
    local zzinv = zinv * zinv
    return CurvePoint{x=r.x * zzinv, y=r.y * zzinv * zinv, z=ONE}
end

-- Raise the coordinates of a point in G2 with z = 1 to P, going back to the same curve.
-- For points with the right order this is the same as multiplying by P, but much faster.
function CurvePoint:frobenius()
    return CurvePoint{x=self.x:conj() * FROBENIUS[3], y=self.y:conj() * FROBENIUS[4], z=ONE}
end

-- Checks if a point with z = 1 is on the curve y^2 = x^3 + b.
function CurvePoint:valid(b)
    return self.y * self.y == self.x * self.x * self.x + b
end

-- Raise to (P^12 - 1) / R, where R is the curve order 36*X^4 + 36*X^3 + 18*X^2 + 6*X + 1
-- See https://eprint.iacr.org/2008/490
local function final_exponentiation(f)
    -- raise to (P^6 - 1) * (P^2 + 1), after this the inverse is the same as conj()
    f = f:conj() * f:inv()
    f = f:frobenius(2) * f
    -- raise to (P^4 - P^2 + 1) / R, which is equal to
    -- P^3 + (6*X^2 + 1)*P^2 - (36*X^3 + 18*X^2 + 12*X - 1)*P - (36*X^3 + 30*X^2 + 18*X + 2)
    local a = pow(pow(f, X), 6)
    local b = pow(a, X)
    local c = pow(pow(b, X), 6) * pow(b, 3) * pow(a, 2)
    return f:frobenius(3)
        * (b * f):frobenius(2)
        * (c:conj() * f):frobenius(1)
        * (c * pow(b, 2) * a * pow(f, 2)):conj()
end

-- Checks if e(p1, q1) * e(p2, q2) * ... = 1, where e is the optimal ate pairing of a point in G1 with
-- a point in G2. A pairing can multiply numbers hidden in points, because e(p*n, q*m) = e(p, q)^(n*m).
-- See https://eprint.iacr.org/2010/354
local function pairing_check(pairs)
    local f = fp12{ONE}
    local ts = {}
    -- replace the point ts[i] with sum, and multiply f by the line used to compute sum evaluated at p,
    -- the line can be multiplied by any Fp2 number because the final exponentiation turns it into 1
    local function step(i, sum)
        local p, t = pairs[i][1], ts[i]
        local zzz = t.z * t.z * t.z
        f = f * fp12{[1] = sum.z*zzz*p.y, [2] = -(sum.m*zzz*p.x), [4] = sum.m*t.x*t.z - t.y*sum.z}
        ts[i] = sum
    end
    for i,pair in ipairs(pairs) do
        ts[i] = pair[2]
    end
    -- go through the bits of 6*X + 2 after the highest
    for bit in (6*X + 2):tobase(2):sub(2):gmatch('.') do
        f = f * f
        for i,pair in ipairs(pairs) do
            step(i, ts[i]:double())
            if bit == '1' then step(i, ts[i] + pair[2]) end
        end
    end
    -- the last two steps add q*P, and subtract q*P^2
    for i,pair in ipairs(pairs) do
        local q1 = pair[2]:frobenius()
        local q2 = q1:frobenius()
        step(i, ts[i] + q1)
        step(i, ts[i] + -q2)
        -- now the point must be -q*P^3, this happens only when q has the right order
        if ts[i] ~= -q2:frobenius() then return false end
    end
    return final_exponentiation(f):isone()
end

-- Verifies a Groth16 proof for the public inputs, using the verification key of what was proved.
-- There must be one input for each point in key.ic after the first, all less than the curve order.
-- See https://eprint.iacr.org/2016/260
local function verify_groth16(key, proof, inputs)
    if not (proof.a:valid(B1) and proof.b:valid(B2) and proof.c:valid(B1)) then
        return false
    end
    -- check that e(a, b) = e(alpha, beta) * e(ic[1] + ic[2]*inputs[1] + ..., gamma) * e(c, delta)
    return pairing_check{
        {-proof.a, proof.b},
        {key.alpha, key.beta},
        {CurvePoint.muladd(key.ic, {bint.one(), table.unpack(inputs)}), key.gamma},
        {proof.c, key.delta},
    }
end

-- SHA-256 constants, the first 32 bits of the fractional part of the square roots of the first 8 primes,
-- and of the cube roots of the first 64 primes.
local SQUARE_ROOTS = {
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
}
local CUBE_ROOTS = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

-- Compute the SHA-256 hash of a string, lua integers are enough because it uses only 32 bit numbers.
-- See https://en.wikipedia.org/wiki/SHA-2
local function sha256(msg)
    local function rotate(x, n)
        return (x >> n | x << (32 - n)) & 0xffffffff
    end
    local h = {table.unpack(SQUARE_ROOTS)}
    msg = msg .. '\x80' .. ('\0'):rep(-(#msg + 9) % 64) .. ('>I8'):pack(#msg * 8)
    for pos=1,#msg,64 do
        local w = {('>' .. ('I4'):rep(16)):unpack(msg, pos)}
        for i=17,64 do
            local x, y = w[i-15], w[i-2]
            local s0 = rotate(x, 7) ~ rotate(x, 18) ~ (x >> 3)
            local s1 = rotate(y, 17) ~ rotate(y, 19) ~ (y >> 10)
            w[i] = (w[i-16] + s0 + w[i-7] + s1) & 0xffffffff
        end
        local a, b, c, d, e, f, g, k = table.unpack(h)
        for i=1,64 do
            local s0 = rotate(a, 2) ~ rotate(a, 13) ~ rotate(a, 22)
            local s1 = rotate(e, 6) ~ rotate(e, 11) ~ rotate(e, 25)
            local t1 = k + s1 + (e & f ~ ~e & g) + CUBE_ROOTS[i] + w[i]
            local t2 = s0 + (a & b ~ a & c ~ b & c)
            a, b, c, d, e, f, g, k = (t1 + t2) & 0xffffffff, a, b, c, (d + t1) & 0xffffffff, e, f, g
        end
        for i,x in ipairs{a, b, c, d, e, f, g, k} do
            h[i] = (h[i] + x) & 0xffffffff
        end
    end
    return ('>' .. ('I4'):rep(8)):pack(table.unpack(h))
end

-- Convert a 256 bit number to a string of bytes.
local function tobytes(x)
    return bint(x):tobe():sub(-32)
end

-- Hash a structure the way RISC Zero does, from its name, the hashes of its fields and other data.
local function hash_struct(name, hashes, data)
    return sha256(sha256(name) .. table.concat(hashes) .. data .. ('<I2'):pack(#hashes))
end

local ZERO_HASH = ('\0'):rep(32)

-- Compute the hash that claims "the program image_id finished successfully with the output journal".
local function hash_claim(image_id, journal)
    return hash_struct('risc0.ReceiptClaim', {
        ZERO_HASH, -- input, not used
        tobytes(image_id), -- memory before the execution, it contains the program
        hash_struct('risc0.SystemState', {ZERO_HASH}, ('<I4'):pack(0)), -- memory after the execution, omitted
        hash_struct('risc0.Output', {sha256(journal), ZERO_HASH}, ''),
    }, ('<I4I4'):pack(0, 0)) -- exit codes of the system and the program
end

-- The verification key and identifiers of RISC Zero 3.2, they are the same for every program. From
-- https://github.com/risc0/risc0-ethereum/tree/main/contracts/src/groth16
local KEY = {
    alpha = g1(
        '16428432848801857252194528405604668803277877773566238944394625302971855135431',
        '16846502678714586896801519656441059708016666274385668027902869494772365009666'
    ),
    beta = g2(
        '16348171800823588416173124589066524623406261996681292662100840445103873053252',
        '3182164110458002340215786955198810119980427837186618912744689678939861918171',
        '19687132236965066906216944365591810874384658708175106803089633851114028275753',
        '4920802715848186258981584729175884379674325733638798907835771393452862684714'
    ),
    gamma = g2(
        '10857046999023057135944570762232829481370756359578518086990519993285655852781',
        '11559732032986387107991004021392285783925812861821192530917403151452391805634',
        '8495653923123431417604973247489272438418190587263600148770280649306958101930',
        '4082367875863433681332203403145435568316851327593401208105741076214120093531'
    ),
    delta = g2(
        '13776295526517056882406280608045376843866026140312896805658835028061628598019',
        '3979111698926899329656411538606563284492333949078961983492581191787456290545',
        '5891463918299861519456144841115889207752683866511158340448524896612230672570',
        '14523279854294807785317265730861893883563657263254895950218965614339622352837'
    ),
    ic = {
        g1(
            '2442174580699830591196047727097357100303075890192267947415615637169239818045',
            '11994918197478864019561444239280545117231997997753974398709288142019090952766'
        ),
        g1(
            '1810312861421227040375570883506786646856072853470771349512576429924983228989',
            '14679779452001552253114908378887317764211205593019725134084361749992050787629'
        ),
        g1(
            '19507928856251313557540965900344409783731774992941526617396064555402907866076',
            '460487499555839230961409713690522194368902875470080302219393861700573979352'
        ),
        g1(
            '7320133503324217067240947661531444804936011039580786380189734143289551877312',
            '4076983774679006989049906302103019017097289043092051219724808950601487771451'
        ),
        g1(
            '11171996094487791331111521171733720750761316522585013776834944393315718868424',
            '7002940729470916567891227241362321839188023510049247193886426051774478454906'
        ),
        g1(
            '1039074687942880189850112251630995211976141875000587957453821157754415689055',
            '2151903056949301137648758725162345080654616994724505973290848735993904954568'
        ),
    },
}
local CONTROL_ROOT = tobytes('0x361e9e5b78c94f38bce5bb51b4c8c0464ade2e6b1a57500bb857a33443d0d775')
local CONTROL_ID = bint('0x069736019ab50c2bf9a78b88153699c17a334997fa665f1cfd9fc8853dcf901b')

-- Verifies that the program image_id was executed and its output was journal.
local function verify(seal, image_id, journal)
    -- coordinates must be less than P, the unsigned comparison also rejects negative numbers
    for _,x in ipairs(seal) do
        if not bint.ult(x, P) then return false end
    end
    local proof = {a=g1(seal[1], seal[2]), b=g2(seal[4], seal[3], seal[6], seal[5]), c=g1(seal[7], seal[8])}
    -- hashes are split in two halves, because 256 bits do not fit in a public input
    local claim = hash_claim(image_id, journal)
    return verify_groth16(KEY, proof, {
        bint.fromle(CONTROL_ROOT:sub(1, 16)), bint.fromle(CONTROL_ROOT:sub(17)),
        bint.fromle(claim:sub(1, 16)), bint.fromle(claim:sub(17)),
        CONTROL_ID,
    })
end

-- A receipt from the tests of RISC Zero, of a program that outputs its private input. From
-- https://github.com/risc0/risc0-ethereum/blob/main/contracts/test/TestReceiptV3_2.sol
local image_id = '0x6a44d559a631f6b1cb290f1e7098e11764c86816ce7f22fd292d8b86c9f82a36' -- hash of the program
local journal = 'just a simple receipt' -- public output of the program
local seal = { -- coordinates of the 3 points of the proof, without the version prefix 0x2f34b762
    '0x00adea5bdf119988b58f8ac0fc66a87cb6793b8a5bfee75509536d174b466f85',
    '0x2444af251e4eaee49e4eefe0fa3c44689bf55a3c92b955a3d3ca55d2a164d622',
    '0x1f9dacf548f18abba95fc14f6ae777bd162a340d521510b3bcc8b9da0994c68f',
    '0x22140b818d92a6a7cb2f462feb3b59e316fee3a931f39efc574fa1c525efcd73',
    '0x2454fdee60cccd5983dd240ed52bd423859fe661005cdc552e08f0f2c4beb96e',
    '0x08f3b2cdb0555a96d68b0259a264859c24c5947c5bac763a8c20e3c4a432dd13',
    '0x0ef5cfe8d489d3baa4d2023870eef974a91cadd246c484b6845596ebf2422efa',
    '0x26fd69e4cd8d041b7b39177b6dbde6439eea786a4580a396954b8d099798672a',
}

assert(sha256('abc') == tobytes('0xba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'))

print('Someone claims to have executed the program:')
print(image_id)
print('And that its output was:')
print(journal)

local ok = verify(seal, image_id, journal)
print('Verification: ' .. tostring(ok))
assert(ok == true)

-- Verification must fail for any other output
local forged_ok = verify(seal, image_id, 'just a forged receipt')
print('Verification of a forged output: ' .. tostring(forged_ok))
assert(forged_ok == false)

print('success!')
