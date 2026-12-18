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

#include <stdint.h>
#include <unistd.h>

#include "fuzz_me.h"

int main(void)
{
    static uint8_t data[4096];
    ssize_t size = read(STDIN_FILENO, data, sizeof(data));
    if (size < 0)
    {
        return 1;
    }
    fuzz_me_magic(data, (size_t)size);
    fuzz_me_sanitizers(data, (size_t)size);
    return 0;
}
