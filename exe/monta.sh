#!/bin/bash
# Monta o CobbleSpin.exe e o CobbleSpin-Launcher.zip (mesmo exe dentro, para o link antigo).
# Precisa do dotnet-sdk-8.0 e da pasta v4.5 do pacote NuGet Microsoft.NETFramework.ReferenceAssemblies.net45
# uso: exe/monta.sh <pasta build/.NETFramework/v4.5>
set -euo pipefail
A=$(cd "$(dirname "$0")" && pwd); R=$1; T=$(mktemp -d); CSC=$(ls /usr/lib/dotnet/sdk/*/Roslyn/bincore/csc.dll | tail -1)
python3 -c "
from PIL import Image
import sys
Image.open(sys.argv[1]).save(sys.argv[2],sizes=[(s,s) for s in (16,24,32,48,64,128,256)])" "$A/../icone.png" "$T/i.ico"
dotnet "$CSC" -nologo -noconfig -nostdlib -deterministic -optimize -target:winexe -platform:anycpu -out:"$A/../CobbleSpin.exe" -win32icon:"$T/i.ico" -win32manifest:"$A/CobbleSpin.manifest" \
 -resource:"$A/../logo.png",logo.png -r:"$R/mscorlib.dll" -r:"$R/System.dll" -r:"$R/System.Core.dll" -r:"$R/System.Drawing.dll" -r:"$R/System.Windows.Forms.dll" "$A/CobbleSpin.cs"
cd "$A/.."; rm -f CobbleSpin-Launcher.zip; python3 -c "
import zipfile
z=zipfile.ZipFile('CobbleSpin-Launcher.zip','w',zipfile.ZIP_DEFLATED); i=zipfile.ZipInfo('CobbleSpin.exe',(2027,1,2,0,0,0)); i.compress_type=8; z.writestr(i,open('CobbleSpin.exe','rb').read())"
rm -rf "$T"; sha256sum CobbleSpin.exe; ls -l CobbleSpin.exe CobbleSpin-Launcher.zip
