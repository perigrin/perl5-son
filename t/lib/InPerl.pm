# ABOUTME: Runs code with the list rules' ported subs (son_lists.c) put back to the Perl they replaced:
# ABOUTME: a Perl rule asked for the port's answer key must not call its helpers in C.
package InPerl;
use v5.42.0;

my @SUBS = map { "SoN::FromOptree::$_" } qw(
    _handed_on_leaves _copied_leaves _top_leaves _operand_kids_of_list _assign_target _arg_place_target _scalar_gv_op _reread_by_consumer
    _assigns_one_array _capture_var _call_may_return_alias _sv_may_be_stored _later_may_store_sv _refuse_list_stored_later
    _refuse_moved_handed_on _refuse_hash_values_stored _refuse_args_handed_on );

sub in_perl ($code) {
    no strict 'refs';
    no warnings 'redefine';
    my %c = map { $_ => \&$_ } grep { $SoN::XS::PERL{$_} } @SUBS;
    *$_ = $SoN::XS::PERL{$_} for keys %c;
    my $answer = eval { $code->() };
    my $died   = $@;
    *$_ = $c{$_} for keys %c;
    die $died if $died;
    return $answer;
}
1;
