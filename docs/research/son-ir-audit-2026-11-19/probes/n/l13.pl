our $x = 1; sub r { my $n = shift; local $x = $x + 1; return $n ? r($n - 1) : $x } print r(3), $x, "\n";
