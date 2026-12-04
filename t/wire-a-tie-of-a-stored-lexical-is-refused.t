# ABOUTME: a tie of a lexical the sub also stores is refused: the walk folds a
# ABOUTME: stored value into later reads, where perl calls STORE and FETCH.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub warnings_of ($src) {
    my $f = "$dir/g.pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    return scalar qx($^X -Ilib -MO=-q,SoN,json,not_package=SoN $f 2>&1 >/dev/null);
}

my $pkg = qq{package C;\nsub TIESCALAR { bless {}, "C" }\nsub FETCH { 42 }\nsub STORE { }\npackage main;\n};
# `$x = 5; print $x` reached the wire as `print 5` (pvm 415's neighbours).
like warnings_of($pkg . qq{tie my \$x, "C";\n\$x = 5;\nprint \$x, "\\n";\n}),
    qr/GAP: a tie of a lexical the sub also stores/, 'a store after the tie';
like warnings_of($pkg . qq{my \$y = 1;\ntie \$y, "C";\nprint \$y, "\\n";\n}),
    qr/GAP: a tie of a lexical the sub also stores/, 'a value before the tie';
unlike warnings_of($pkg . qq{tie my \$x, "C";\nprint \$x, "\\n";\n}),
    qr/GAP: a tie/, 'a tie read only is not refused';
unlike warnings_of($pkg . qq{tie my \$x, "C";\nprint tied(\$x) ? "t" : "u", "\\n";\n}),
    qr/GAP: a tie/, 'tied() of it is not a store (pvm 416)';

# EACH READ IS A FETCH, and the wire says none is: `my $v = $c` read nowhere
# was dropped, and FETCH ran once for perl's three (audit 8 R26).
like warnings_of($pkg . qq{tie my \$c, "C";\nmy \$v = \$c;\n\$v = \$c;\nprint \$c, "\\n";\n}),
    qr/GAP: a tied lexical read more than once/, 'three reads';
like warnings_of($pkg . qq{tie my \$c, "C";\nfor (1 .. 3) { my \$v = \$c }\nprint \$c, "\\n";\n}),
    qr/GAP: a tied lexical read more than once/, 'a read in a loop and one after';
# ...and a read in a sub that closes over it is not this sub's to see.
like warnings_of($pkg . qq{tie my \$c, "C";\nsub f { print \$c }\nf();\n}),
    qr/GAP: a tied lexical read more than once/, 'a named sub closes over it';
like warnings_of($pkg . qq{tie my \$c, "C";\nmy \$f = sub { print \$c };\n\$f->();\n}),
    qr/GAP: a tied lexical read more than once/, 'an anonymous sub closes over it';

# AN ELEMENT OF A TIED HASH OR ARRAY taken as a place (`$h{a}++`, `f($h{a})`)
# was read twice, or read where perl FETCHes nothing (audit 8 R26).
my $hpkg = qq{package H;\nsub TIEHASH { bless {}, "H" }\nsub FETCH { 42 }\nsub STORE { }\npackage main;\n};
for my $body (q{$h{a}++;}, q{--$h{a};}, q{sub f { } f($h{a});}, q{my $k = "a"; $h{$k}++;}) {
    like warnings_of($hpkg . qq{tie my %h, "H";\n$body\nprint "x\\n";\n}),
        qr/GAP: an element of a tied hash or array taken as a place/, "refused: $body";
}
unlike warnings_of($hpkg . qq{tie my %h, "H";\n\$h{a} = 5;\nmy \$x = \$h{a} + \$h{a};\nprint "\$x\\n";\n}),
    qr/GAP: an element of a tied/, 'a store and reads are not refused';

done_testing;
