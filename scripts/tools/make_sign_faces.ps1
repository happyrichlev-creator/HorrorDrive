# Draws the faces of the road signs onto the pack's own worn sign textures (assets/norwood_env/textures/M_Sign_*).
# The sign models stay the pack's; only the picture on the plate changes.
#   powershell -File scripts/tools/make_sign_faces.ps1      (from the project folder)
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Drawing; using System.Drawing.Imaging; using System.Runtime.InteropServices;
public static class Px {
	static byte[] Get(Bitmap b, out BitmapData d) { d = b.LockBits(new Rectangle(0,0,b.Width,b.Height), ImageLockMode.ReadWrite, PixelFormat.Format32bppArgb);
		var a = new byte[d.Stride*b.Height]; Marshal.Copy(d.Scan0, a, 0, a.Length); return a; }
	static void Put(Bitmap b, BitmapData d, byte[] a) { Marshal.Copy(a, 0, d.Scan0, a.Length); b.UnlockBits(d); }
	// removes the arrow from the yellow warning plate, keeping its dirt
	public static void EraseArrow(Bitmap b) { BitmapData d; var a = Get(b, out d); int w=b.Width, h=b.Height; var m = new bool[w*h];
		for (int y=(int)(h*.22); y<h*.74; y++) for (int x=(int)(w*.28); x<w*.75; x++) { int i=(y*w+x)*4; if (a[i+2] < 150 && Math.Abs(x-w*.5)+Math.Abs(y-h*.5) < w*.387)
			for (int v=-7; v<=7; v++) for (int u=-7; u<=7; u++) m[(y+v)*w+x+u]=true; }
		var s=(byte[])a.Clone(); var r=new Random(3);
		for (int y=0; y<h; y++) for (int x=0; x<w; x++) if (m[y*w+x]) { int i=(y*w+x)*4;
			int[] c = { y*w+(w-1-x), (h-1-y)*w+x, (h-1-y)*w+(w-1-x) }; int p=-1;
			foreach (int q in c) if (!m[q] && s[q*4+2] > 170) { p=q; break; }
			int n=r.Next(-4,5); if (p>=0) for (int k=0;k<3;k++) a[i+k]=s[p*4+k];
			else { a[i]=(byte)(38+n); a[i+1]=(byte)(196+n); a[i+2]=(byte)(238+n); } }
		Put(b,d,a); }
	public static void Mul(Bitmap b, double r, double g, double bl) { BitmapData d; var a = Get(b, out d);
		for (int i=0;i<a.Length;i+=4) { a[i]=(byte)Math.Min(255,a[i]*bl); a[i+1]=(byte)Math.Min(255,a[i+1]*g); a[i+2]=(byte)Math.Min(255,a[i+2]*r); } Put(b,d,a); }
	public static void GreenToBlue(Bitmap b) { BitmapData d; var a = Get(b, out d);
		for (int i=0;i<a.Length;i+=4) { int B=a[i],G=a[i+1],R=a[i+2]; if (G > R+25) { double t=Math.Min(1,(G-R-25)/30.0);
			a[i]=(byte)(B+t*(Math.Min(255,G*1.45)-B)); a[i+1]=(byte)(G+t*(G*.62-G)); a[i+2]=(byte)(R+t*(R*.7-R)); } } Put(b,d,a); }
}
'@
$tex = 'assets\norwood_env\textures'
$out = 'assets\norwood_env\textures\sign_faces'; New-Item -ItemType Directory -Force $out | Out-Null
$ink = [Drawing.Color]::FromArgb(255, 24, 24, 27); $paint = [Drawing.Color]::FromArgb(238, 214, 216, 208)

function Open-Plate($name) {
	$f = Get-ChildItem "$tex\M_Sign_$name" -File | Where-Object Name -match 'albedo\.(jpg|png)$' | Select-Object -First 1
	$i = [Drawing.Image]::FromFile($f.FullName); $b = New-Object Drawing.Bitmap 1024, 1024, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
	$g = [Drawing.Graphics]::FromImage($b); $g.DrawImage($i, 0, 0, 1024, 1024); $g.Dispose(); $i.Dispose(); $b
}
# canvas in centimetres of the real plate, so letters are not stretched
function New-Canvas($b, $w, $h) {
	$g = [Drawing.Graphics]::FromImage($b); $g.SmoothingMode = 'AntiAlias'; $g.ScaleTransform(1024 / $w, 1024 / $h); $g
}
function Add-Text($g, [string]$s, [double]$cx, [double]$cy, [double]$cap, $color, [double]$maxw = 1000, [string]$family = 'Bahnschrift SemiCondensed') {
	$p = New-Object Drawing.Drawing2D.GraphicsPath
	$p.AddString($s, (New-Object Drawing.FontFamily $family), 1, 100, (New-Object Drawing.PointF 0, 0), [Drawing.StringFormat]::GenericTypographic)
	$q = New-Object Drawing.Drawing2D.GraphicsPath
	$q.AddString('H', (New-Object Drawing.FontFamily $family), 1, 100, (New-Object Drawing.PointF 0, 0), [Drawing.StringFormat]::GenericTypographic)
	$p.FillMode = 'Winding'; $r = $p.GetBounds(); $hb = $q.GetBounds(); $k = [Math]::Min($cap / $hb.Height, $maxw / $r.Width)
	$m = New-Object Drawing.Drawing2D.Matrix; $m.Translate($cx, $cy); $m.Scale($k, $k); $m.Translate(-($r.X + $r.Width / 2), -($hb.Y + $hb.Height / 2)); $p.Transform($m)
	$g.FillPath((New-Object Drawing.SolidBrush $color), $p)
}
function Add-Poly($g, $pts, $color) {
	$a = New-Object 'Drawing.PointF[]' ($pts.Count / 2); for ($i = 0; $i -lt $a.Count; $i++) { $a[$i] = New-Object Drawing.PointF $pts[2 * $i], $pts[2 * $i + 1] }
	$g.FillPolygon((New-Object Drawing.SolidBrush $color), $a)
}
function Add-Arrow($g, [double]$x, [double]$y, [double]$s, [double]$dir, $color) {      # horizontal arrow, dir -1 = left
	$p = @(-1, 0, 0, -0.75, 0, -0.27, 1, -0.27, 1, 0.27, 0, 0.27, 0, 0.75); $q = @()
	for ($i = 0; $i -lt $p.Count; $i += 2) { $q += ($x - $dir * $p[$i] * $s); $q += ($y + $p[$i + 1] * $s) }
	Add-Poly $g $q $color
}
function Save-Face($g, $b, $name) { $g.Dispose(); $b.Save("$out\$name.png", [Drawing.Imaging.ImageFormat]::Png); $b.Dispose(); $name }

# --- white plates, 61 x 76 cm
foreach ($v in 25, 35, 40, 50, 60) {
	$b = Open-Plate White; $g = New-Canvas $b 61 76
	Add-Text $g 'SPEED' 30.5 13.5 9.5 $ink 46; Add-Text $g 'LIMIT' 30.5 27 9.5 $ink 46; Add-Text $g "$v" 30.5 51.5 27 $ink 48 'Bahnschrift SemiBold SemiConden'
	Save-Face $g $b "speed_$v"
}
$b = Open-Plate White; $g = New-Canvas $b 61 76
Add-Text $g 'DO' 30.5 15 12 $ink 48; Add-Text $g 'NOT' 30.5 38 12 $ink 48; Add-Text $g 'PASS' 30.5 61 12 $ink 48; Save-Face $g $b 'do_not_pass'
$b = Open-Plate White; $g = New-Canvas $b 61 76
Add-Text $g 'REDUCED' 30.5 15 9 $ink 50; Add-Text $g 'SPEED' 30.5 38 10 $ink 48; Add-Text $g 'AHEAD' 30.5 61 10 $ink 48; Save-Face $g $b 'reduced_speed'
foreach ($d in -1, 1) {
	$b = Open-Plate White; [Px]::Mul($b, 1.22, 0.95, 0.12); $g = New-Canvas $b 61 76
	$q = @(); foreach ($p in @(-17, -30), @(1, -30), @(19, 0), @(1, 30), @(-17, 30), @(1, 0)) { $q += 30.5 + $d * $p[0]; $q += 38 + $p[1] }
	Add-Poly $g $q $ink; $n = 'chevron_right'; if ($d -lt 0) { $n = 'chevron_left' }; Save-Face $g $b $n
}

# --- yellow diamonds, 102 x 102 cm
$b = Open-Plate Warning; $b.RotateFlip('RotateNoneFlipX'); $g = New-Canvas $b 100 100; Save-Face $g $b 'turn_left'
$b = Open-Plate Warning; $g = New-Canvas $b 100 100; Save-Face $g $b 'turn_right'
function Open-Diamond { $b = Open-Plate Warning; [Px]::EraseArrow($b); $b }
foreach ($d in -1, 1) {      # side road
	$b = Open-Diamond; $g = New-Canvas $b 100 100
	Add-Poly $g @(45, 24, 55, 24, 55, 76, 45, 76) $ink; Add-Poly $g @(50, 45, (50 + $d * 24), 45, (50 + $d * 24), 54, 50, 54) $ink
	$n = 'side_road_right'; if ($d -lt 0) { $n = 'side_road_left' }; Save-Face $g $b $n
}
foreach ($d in -1, 1) {      # winding road, first bend to the side d
	$b = Open-Diamond; $g = New-Canvas $b 100 100
	$pen = New-Object Drawing.Pen $ink, 9; $path = New-Object Drawing.Drawing2D.GraphicsPath
	$path.AddBezier((50 - $d * 5), 80, (50 - $d * 5), 66, (50 + $d * 13), 66, (50 + $d * 10), 54); $path.AddBezier((50 + $d * 10), 54, (50 + $d * 6), 44, (50 - $d * 13), 46, (50 - $d * 5), 33)
	$pen.LineJoin = 'Round'; $g.DrawPath($pen, $path)
	Add-Poly $g @((50 - $d * 5 - 11), 36, (50 + $d * 1), 17, (50 - $d * 5 + 13), 38) $ink
	$n = 'winding_right'; if ($d -lt 0) { $n = 'winding_left' }; Save-Face $g $b $n
}
$b = Open-Diamond; $g = New-Canvas $b 100 100
Add-Text $g 'PAVEMENT' 50 42 10 $ink 66; Add-Text $g 'ENDS' 50 60 11 $ink 60; Save-Face $g $b 'pavement_ends'

# --- stop: an octagon inside the diamond plate, the rest of the plate is cut away by the alpha
$b = Open-Plate White; [Px]::Mul($b, 0.86, 0.10, 0.11); $g = [Drawing.Graphics]::FromImage($b)
$g.SmoothingMode = 'AntiAlias'; $full = New-Object Drawing.Drawing2D.GraphicsPath; $full.AddRectangle((New-Object Drawing.Rectangle -1, -1, 1026, 1026))
function Get-Octagon($r) { $a = New-Object 'Drawing.PointF[]' 8; for ($i = 0; $i -lt 8; $i++) { $t = [Math]::PI * (0.125 + $i * 0.25); $a[$i] = New-Object Drawing.PointF (512 + $r * [Math]::Cos($t)), (512 + $r * [Math]::Sin($t)) }; , $a }
$pen = New-Object Drawing.Pen $paint, 15; $g.DrawPolygon($pen, (Get-Octagon 358))
$full.AddPolygon((Get-Octagon 378)); $g.CompositingMode = 'SourceCopy'; $g.FillPath((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(0, 120, 20, 20))), $full); $g.CompositingMode = 'SourceOver'
$g.ScaleTransform(10.24, 10.24); Add-Text $g 'STOP' 50 50 25 $paint 57; Save-Face $g $b 'stop'

# --- guide plates, 183 x 92 cm
function New-Guide($name, $blue, [scriptblock]$draw) {
	$b = Open-Plate Guide; if ($blue) { [Px]::GreenToBlue($b) }; $g = New-Canvas $b 183 92; & $draw $g; Save-Face $g $b $name
}
New-Guide 'lake_pine_ridge' $false { param($g) Add-Text $g 'Lake' 91.5 29 20 $paint 150; Add-Text $g 'Pine Ridge' 91.5 62 22 $paint 156 }
New-Guide 'distances' $false { param($g) Add-Text $g 'Lake Pine Ridge' 73 30 14 $paint 112; Add-Text $g '2' 158 30 16 $paint; Add-Text $g 'Pine Ridge Gas' 73 61 14 $paint 112; Add-Text $g '2' 158 61 16 $paint }
New-Guide 'gas_1_mile' $true { param($g) Add-Text $g 'GAS - FOOD' 91.5 29 19 $paint 150; Add-Text $g '1 MILE' 91.5 62 19 $paint 150 }
New-Guide 'gas_quarter' $true { param($g) Add-Text $g 'GAS - FOOD' 91.5 29 19 $paint 150; Add-Text $g '1/4 MILE' 91.5 62 19 $paint 150 }
New-Guide 'gas_left' $true { param($g) Add-Text $g 'GAS - FOOD' 91.5 29 19 $paint 150; Add-Arrow $g 91.5 62 24 -1 $paint }
New-Guide 'gas_right' $true { param($g) Add-Text $g 'GAS - FOOD' 91.5 29 19 $paint 150; Add-Arrow $g 91.5 62 24 1 $paint }
New-Guide 'lake_left' $false { param($g) Add-Text $g 'Lake Pine Ridge' 91.5 29 17 $paint 152; Add-Arrow $g 91.5 62 24 -1 $paint }
New-Guide 'lake_right' $false { param($g) Add-Text $g 'Lake Pine Ridge' 91.5 29 17 $paint 152; Add-Arrow $g 91.5 62 24 1 $paint }
