// Package zipcrypto implements the traditional PKWARE ("ZipCrypto") stream
// cipher. It is the only ZIP encryption that Windows Explorer can open
// without third-party tools.
//
// The cipher is weak (known-plaintext attacks are practical). It is used here
// purely for compatibility.
package zipcrypto

import (
	"hash/crc32"
	"io"
)

// HeaderLen is the length of the random header that precedes encrypted data.
const HeaderLen = 12

// Cipher holds the three 32-bit keys of the ZipCrypto state machine.
type Cipher struct {
	k0, k1, k2 uint32
}

// New initialises a cipher from a password. The password should be ASCII;
// ZIP does not define the encoding of non-ASCII passwords.
func New(password []byte) *Cipher {
	c := &Cipher{k0: 0x12345678, k1: 0x23456789, k2: 0x34567890}
	for _, b := range password {
		c.update(b)
	}
	return c
}

func crcByte(crc uint32, b byte) uint32 {
	return crc32.IEEETable[byte(crc)^b] ^ (crc >> 8)
}

func (c *Cipher) update(b byte) {
	c.k0 = crcByte(c.k0, b)
	c.k1 = (c.k1+(c.k0&0xff))*134775813 + 1
	c.k2 = crcByte(c.k2, byte(c.k1>>24))
}

func (c *Cipher) streamByte() byte {
	t := uint16(c.k2) | 2
	return byte((t * (t ^ 1)) >> 8)
}

// Encrypt encrypts src into dst (they may be the same slice).
func (c *Cipher) Encrypt(dst, src []byte) {
	for i, p := range src {
		dst[i] = p ^ c.streamByte()
		c.update(p)
	}
}

// Decrypt decrypts src into dst (they may be the same slice).
func (c *Cipher) Decrypt(dst, src []byte) {
	for i, e := range src {
		p := e ^ c.streamByte()
		c.update(p)
		dst[i] = p
	}
}

// EncryptedHeader returns the 12-byte encrypted header for an entry. The first
// eleven bytes are random; the last one is the high byte of the entry's CRC-32,
// which lets the extractor reject a wrong password quickly. The same cipher
// must then be used to encrypt the entry's data.
func (c *Cipher) EncryptedHeader(rnd io.Reader, crc uint32) ([HeaderLen]byte, error) {
	var h [HeaderLen]byte
	if _, err := io.ReadFull(rnd, h[:HeaderLen-1]); err != nil {
		return h, err
	}
	h[HeaderLen-1] = byte(crc >> 24)
	c.Encrypt(h[:], h[:])
	return h, nil
}
