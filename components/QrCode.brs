' Local QR byte encoder: version 4-L, mask 0, up to 78 ASCII bytes.
' Caller draws the returned 33 x 33 matrix with a four-module white border.
function qrMatrix(text as string)
    if Len(text) > 78 then return invalid
    bits = []
    qrBits(bits, 4, 4)   ' byte mode
    qrBits(bits, Len(text), 8)
    for i = 1 to Len(text)
        c = Asc(Mid(text, i, 1))
        if c < 0 or c > 127 then return invalid
        qrBits(bits, c, 8)
    end for
    qrBits(bits, 0, 4)
    while bits.count() mod 8 <> 0
        bits.push(0)
    end while
    data = []
    for i = 0 to bits.count() - 1 step 8
        b = 0
        for j = 0 to 7
            b = b * 2 + bits[i + j]
        end for
        data.push(b)
    end for
    pad = 236
    while data.count() < 80
        data.push(pad)
        pad = 253 - pad
    end while
    ' Reed-Solomon generator over GF(256), primitive polynomial 0x11D.
    gen = [1]
    root = 1
    for i = 0 to 19
        nextGen = []
        for j = 0 to gen.count()
            nextGen.push(0)
        end for
        for j = 0 to gen.count() - 1
            nextGen[j] = qrXor(nextGen[j], gen[j])
            nextGen[j + 1] = qrXor(nextGen[j + 1], qrMultiply(gen[j], root))
        end for
        gen = nextGen
        root = qrMultiply(root, 2)
    end for
    ecc = []
    for i = 0 to 19
        ecc.push(0)
    end for
    for each b in data
        factor = qrXor(b, ecc.shift())
        ecc.push(0)
        for j = 0 to 19
            ecc[j] = qrXor(ecc[j], qrMultiply(gen[j + 1], factor))
        end for
    end for
    data.append(ecc)
    cells = []
    for y = 0 to 32
        row = []
        for x = 0 to 32
            row.push(invalid)
        end for
        cells.push(row)
    end for
    ' Finder patterns and their white separators.
    for each corner in [[0, 0], [26, 0], [0, 26]]
        for dy = -1 to 7
            y = corner[1] + dy
            if y >= 0 and y < 33 then
                for dx = -1 to 7
                    x = corner[0] + dx
                    if x >= 0 and x < 33 then
                        edge = (dx = 0 or dx = 6 or dy = 0 or dy = 6)
                        inside = (dx >= 0 and dx <= 6 and dy >= 0 and dy <= 6)
                        center = (dx >= 2 and dx <= 4 and dy >= 2 and dy <= 4)
                        cells[y][x] = (inside and edge) or center
                    end if
                end for
            end if
        end for
    end for
    ' Version 4 has one alignment pattern outside the finders.
    for dy = -2 to 2
        for dx = -2 to 2
            cells[26 + dy][26 + dx] = (Abs(dx) = 2 or Abs(dy) = 2 or (dx = 0 and dy = 0))
        end for
    end for
    for i = 8 to 24
        cells[6][i] = (i mod 2 = 0)
        cells[i][6] = (i mod 2 = 0)
    end for
    ' BCH format bits for correction level L and mask 0 (0x77C4).
    format = 30660
    for i = 0 to 14
        dark = (format mod 2 = 1)
        format = Int(format / 2)
        if i < 6 then
            y = i
        else if i < 8 then
            y = i + 1
        else
            y = 18 + i
        end if
        cells[y][8] = dark
        if i < 8 then
            x = 32 - i
        else if i = 8 then
            x = 7
        else
            x = 14 - i
        end if
        cells[8][x] = dark
    end for
    cells[25][8] = true
    ' Data runs upward/downward through pairs of columns, skipping timing.
    bit = 0
    y = 32
    direction = -1
    x = 32
    while x > 0
        if x = 6 then x = 5
        while true
            for col = x to x - 1 step -1
                if cells[y][col] = invalid then
                    dark = false
                    if bit < data.count() * 8 then
                        b = data[Int(bit / 8)]
                        dark = ((Int(b / (2 ^ (7 - (bit mod 8)))) mod 2) = 1)
                    end if
                    if (y + col) mod 2 = 0 then dark = not dark
                    cells[y][col] = dark
                    bit = bit + 1
                end if
            end for
            y = y + direction
            if y < 0 or y > 32 then
                y = y - direction
                direction = -direction
                exit while
            end if
        end while
        x = x - 2
    end while
    return cells
end function

sub qrBits(bits, value, count)
    for i = count - 1 to 0 step -1
        bits.push(Int(value / (2 ^ i)) mod 2)
    end for
end sub

function qrMultiply(a, b) as integer
    product = 0
    while b > 0
        if b mod 2 = 1 then product = qrXor(product, a)
        b = Int(b / 2)
        a = a * 2
        if a >= 256 then a = qrXor(a, 285)
    end while
    return product
end function

function qrXor(a, b) as integer
    return (a or b) - (a and b)
end function
