package zipcrypto

import (
	"bytes"
	"hash/crc32"
	"math/rand"
	"testing"
)

func TestRoundTrip(t *testing.T) {
	data := []byte("The quick brown fox jumps over the lazy dog")
	enc := make([]byte, len(data))
	New([]byte("secret")).Encrypt(enc, data)
	if bytes.Equal(enc, data) {
		t.Fatal("not encrypted")
	}
	dec := make([]byte, len(enc))
	New([]byte("secret")).Decrypt(dec, enc)
	if !bytes.Equal(dec, data) {
		t.Fatal("round trip mismatch")
	}
	bad := make([]byte, len(enc))
	New([]byte("other")).Decrypt(bad, enc)
	if bytes.Equal(bad, data) {
		t.Fatal("wrong password decrypted")
	}
}

func TestHeaderCheckByte(t *testing.T) {
	crc := crc32.ChecksumIEEE([]byte("hello"))
	enc := New([]byte("pw"))
	h, err := enc.EncryptedHeader(rand.New(rand.NewSource(1)), crc)
	if err != nil {
		t.Fatal(err)
	}
	dec := New([]byte("pw"))
	var plain [HeaderLen]byte
	dec.Decrypt(plain[:], h[:])
	if plain[HeaderLen-1] != byte(crc>>24) {
		t.Fatalf("check byte %x want %x", plain[HeaderLen-1], byte(crc>>24))
	}
}
