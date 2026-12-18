// Copyright (c) Thulio Ferraz Assis 2026
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

#ifndef TESTS_AFLPLUSPLUS_FUZZ_ME_H
#define TESTS_AFLPLUSPLUS_FUZZ_ME_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Aborts when the input starts with "bug!", checked one byte per branch.
void fuzz_me(const uint8_t *data, size_t size);

// Aborts when the input starts with a 12-byte magic value, which takes CMPLOG
// to find.
void fuzz_me_magic(const uint8_t *data, size_t size);

// Overflows a heap buffer when the input starts with "a" and a signed integer
// when it starts with "u". Neither crashes without its sanitizer.
void fuzz_me_sanitizers(const uint8_t *data, size_t size);

#ifdef __cplusplus
}
#endif

#endif
