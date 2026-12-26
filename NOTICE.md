# Notices

XKey - Vietnamese input method for macOS
Copyright (C) 2025-2026 XKey Contributors

XKey is free software: you can redistribute it and/or modify it under the terms
of the GNU General Public License version 3, as published by the Free Software
Foundation. It is distributed WITHOUT ANY WARRANTY. See [LICENSE](LICENSE).

## OpenKey

Parts of the typing engine were ported from C++ to Swift and then modified.

- Source: https://github.com/tuyenvm/OpenKey
- Copyright (C) 2019 Tuyen Mai
- License: GPL-3.0
- Files: `VNEngine.swift`, `VNEngineAdvanced.swift`, `VNEngineMacro.swift`,
  `VNEngineSmartSwitch.swift`, `VietnameseData.swift`, `ConvertTool.swift`,
  `SmartSwitchManager.swift`, `MacroManager.swift` in `XKey/Core/Engine/`, and
  some tone placement rules in `XKey/Core/Models/VowelSequenceValidator.swift`

## UniKey

The vowel sequence table and tone placement rules in
`XKey/Core/Models/VowelSequenceValidator.swift` are based on `ukengine`, and were
modified.

- Source: https://www.unikey.org
- Copyright (C) 2000-2005 Pham Kim Long
- License: LGPL-2.0-or-later, used here under GPL-3.0

## Earlier XKey versions

XKey was published under the MIT License before it moved to GPL-3.0.
Contributions made under that license keep this notice:

```text
MIT License

Copyright (c) 2025 XKey

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
