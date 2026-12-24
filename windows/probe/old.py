import hashlib,sys
from pathlib import Path
pkg=Path(sys.argv[1]); f=pkg/'test/Test.ps1'; s=Path(sys.argv[2]).read_bytes().decode('utf-8-sig').replace('\r\n','\n')
for a,b in ((', $server = $false'.replace(', ','; ',1),''),("        $server = $os.ProductType -ne 1 # у Windows Server 2025 тот же номер сборки, что у Windows 11\n",''),("    if ($server) { Set-Check 'system' $NONE \"Сборка $build, Windows Server. Это не Windows 11, результат справочный\" }\n    elseif",'    if')):
    assert s.count(a)==1,a; s=s.replace(a,b)
d=b'\xef\xbb\xbf'+s.replace('\n','\r\n').encode()
want={'test/Test.ps1':'2a6d4a3b71b98ea1cbefd9d4e86fd6d4a983b1d951debff518f0938715a28a58','test/Harness.cs':'e8c96eb3dce3f414af00728814f705488c92ddb2dc5ca53edfdf30ee55630aaf','test/Pixels.cs':'83a9f2f4e99a8c066587116313cfcc9393136b5574a29d8452d37704b1f924b3','Start-Test.cmd':'9eb0ddbbb2ce9af723db88e64aec86d6ce989dc9d2d0712cb8da55d966a08041'}
f.write_bytes(d)
for n,h in want.items():
    got=hashlib.sha256((pkg/n).read_bytes()).hexdigest(); print(n,got==h); assert got==h
p=pkg/'SHA256SUMS.txt'; names=[l[66:] for l in p.read_text().splitlines() if l]
p.write_bytes(''.join(f"{hashlib.sha256((pkg/n).read_bytes()).hexdigest()}  {n}\r\n" for n in names).encode())
