sub mk { my $v = shift; (sub { $v }, sub { $v = shift }) } my ($g, $s) = mk(1); $s->(7); print $g->(), "\n";
