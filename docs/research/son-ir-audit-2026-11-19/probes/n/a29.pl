sub f { \$_[0] } my $x = 1; ${ f($x) } = 4; print "$x\n";
