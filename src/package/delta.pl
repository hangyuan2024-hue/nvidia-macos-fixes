# 每个驱动文件的每一个版本：都记成和原版之间的差别。用法（表 = deltas.txt）：
#   delta.pl 表 state [前缀]                哪个文件现在是什么版本：final 改好的  stock 原版  其他名字 以前改过的  unknown 不认识  missing 没有
#   delta.pl 表 make 哪个文件 现在的文件 要哪个版本 写到哪里     只有校验值全部对得上才写
use strict; use warnings; use Digest::SHA;
my ($table, $what, @a) = @ARGV; my (%file, @order, $v);
open(my $t, '<', $table) or die "table\n";
while (<$t>) {
  chomp; my @w = split / /, $_, 4;
  if ($w[0] eq 'F') { $file{$w[1]} = { stock => $w[2], path => $w[3], v => {} }; push @order, $w[1]; $v = undef }
  elsif ($w[0] eq 'V') { $v = { sha => $w[2], e => [] }; $file{$w[1]}{v}{$w[3]} = $v }
  elsif (@w == 3 && $v) { push @{$v->{e}}, [hex $w[0], $w[1], $w[2]] }
  else { die "bad line in the table\n" }
}
close $t;
sub sha { my $d = Digest::SHA->new(256); $d->add($_[0]); $d->hexdigest }
sub rd { my ($p) = @_; local $/; open(my $f, '<:raw', $p) or return undef; my $d = <$f>; close $f; $d }
sub name { my ($k, $h) = @_; return 'stock' if $h eq $file{$k}{stock}; for my $n (keys %{$file{$k}{v}}) { return $n if $file{$k}{v}{$n}{sha} eq $h } return '' }
if ($what eq 'state') {
  my $pre = @a ? $a[0] : ''; for my $k (@order) { my $d = rd($pre . $file{$k}{path}); print "$k ", (defined $d ? name($k, sha($d)) || 'unknown' : 'missing'), "\n" }
  exit 0;
}
if ($what eq 'make' && @a == 4) {
  my ($k, $in, $want, $out) = @a; my $f = $file{$k} or die "no such file\n"; my $d = rd($in); defined $d or die "read\n"; my $n = name($k, sha($d)) or die "unknown version\n";
  my $to = $want eq 'stock' ? $f->{stock} : $f->{v}{$want} ? $f->{v}{$want}{sha} : die "no such version\n";
  my $go = sub { my ($e, $x, $y) = @_; for my $l (@$e) { my ($o, $p, $q) = ($l->[0], pack('H*', $l->[$x]), pack('H*', $l->[$y])); length $p == length $q && $o + length $p <= length $d && substr($d, $o, length $p) eq $p or die "mismatch at $o\n"; substr($d, $o, length $p) = $q } };
  if ($n ne $want) { if ($n ne 'stock') { $go->($f->{v}{$n}{e}, 2, 1); sha($d) eq $f->{stock} or die "the original does not come back\n" } $go->($f->{v}{$want}{e}, 1, 2) if $want ne 'stock' }
  sha($d) eq $to or die "the result is not what it should be\n";
  open(my $o, '>:raw', $out) or die "write\n"; print $o $d or die "write\n"; close $o or die "write\n"; exit 0;
}
die "usage\n";
