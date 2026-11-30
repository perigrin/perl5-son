our $x = 1; my $s = join ",", local($x), do { $x = 9; "d" }; print "$s\n";
