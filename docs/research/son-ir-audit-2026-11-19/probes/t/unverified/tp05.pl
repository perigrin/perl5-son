our $x = 1; sub f { join ",", map { $_ // "u" } @_ } print f($x, local($x) = 9), "$x\n";
