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

#include "fuzz_me.h"

#include <stdlib.h>
#include <string.h>

void fuzz_me(const uint8_t *data, size_t size)
{
    if (size >= 1 && data[0] == 'b')
    {
        if (size >= 2 && data[1] == 'u')
        {
            if (size >= 3 && data[2] == 'g')
            {
                if (size >= 4 && data[3] == '!')
                {
                    abort();
                }
            }
        }
    }
}

void fuzz_me_magic(const uint8_t *data, size_t size)
{
    uint32_t head;
    if (size < sizeof(head) + 8)
    {
        return;
    }
    memcpy(&head, data, sizeof(head));
    if (head == 0x21474742 && memcmp(data + sizeof(head), "GCCAFL++", 8) == 0)
    {
        abort();
    }
}
