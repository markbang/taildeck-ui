package main

import (
	"testing"

	tsbridge "github.com/markbang/taildeck/bridge"
)

func TestLateHerdrDialCannotReplaceRetry(t *testing.T) {
	defer takeHerdr()
	first := herdrSeq
	takeHerdr()
	if _, ok := publishHerdr(first, new(tsbridge.Herdr)); ok {
		t.Fatal("a dial completed after close and restored the connection")
	}
	retry := new(tsbridge.Herdr)
	if _, ok := publishHerdr(herdrSeq, retry); !ok {
		t.Fatal("retry rejected")
	}
	if _, ok := publishHerdr(first, new(tsbridge.Herdr)); ok {
		t.Fatal("late dial replaced the retry")
	}
	if got, err := currentHerdr(); err != nil || got != retry {
		t.Fatalf("lost the retry: %v", err)
	}
}
