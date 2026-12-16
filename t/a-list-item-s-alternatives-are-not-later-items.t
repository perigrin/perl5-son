# ABOUTME: The two sides of && || // and the arms of ?: are alternatives, not a list's later items:
# ABOUTME: the side perl hands on ran last, so the other side cannot store it after it is handed on.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

# FOUND SELF-HOSTING chalk's t/ (49 files): `diag $r->{why} // explain $r`.
# `//` hands on $r->{why} only when it is defined, and then explain never runs;
# when explain runs, its value is handed on, not the element. The list rule
# took the element and explain as two items, the later storing the earlier.

my $dir = tempdir( CLEANUP => 1 );
sub gap ($src) {
    my $f = "$dir/g" . int( rand 1e9 ) . '.pl';
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $err = qx($^X -Ilib -MO=-q,SoN,json $f 2>&1 >/dev/null);
    return $err =~ /(GAP: a list item perl hands on as an SV[^\n]*)/ ? $1 : '';
}

my $pre = 'use v5.42.0; sub ex { $_[0]{why} = "z"; return "e" } sub d { print "@_\n" } my $r = {};';
is gap("$pre d(\$r->{why} // ex(\$r));\n"),           '', 'the left of // and a right that stores it: lowered (perl prints e)';
is gap("$pre d(\$r->{why} || ex(\$r));\n"),           '', '...of ||';
is gap("$pre d(\$r->{n} ? \$r->{why} : ex(\$r));\n"), '', '...an arm of ?: and the other arm';
like gap( ( $pre =~ s/my \$r = \{\};/my \$r = {why => "a"};/r ) . " d(\$r->{why} // 'q', ex(\$r));\n" ), qr/list item/, 'a later ITEM that stores it: still refused (perl prints z e)';

done_testing;
