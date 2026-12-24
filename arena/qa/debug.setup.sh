# plant a bug: a fraction like 12.5 is accepted as an integer
sed -i "s/for c in s\[dot + 1..\] { if c != '0' { return .None } }/for c in s[dot + 1..] { if c != '0' { break } }/" src/jint.blood
grep -q "if c != '0' { break }" src/jint.blood
