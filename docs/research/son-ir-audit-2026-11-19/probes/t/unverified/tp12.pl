our $x = 1; my @l = (local($x), $x = 9); print join(",", map { $_ // "u" } @l), "$x\n";
