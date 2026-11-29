// tokens.v has the tokens of the lexer (see tokenize_with_features), and the
// key words of the parser (see parser.v).

module vsql

// The value of each token is its position in token_labels. 0 is the end of the
// statement (see Parser.peek). The operators are the
// <SQL terminal character>s, and some of the <delimiter token>s.
//
// ISO/IEC 9075-2:2023, 5.1, <SQL terminal character>

const token_a = 1
const token_abort = 2
const token_absolute = 3
const token_action = 4
const token_ada = 5
const token_add = 6
const token_admin = 7
const token_after = 8
const token_always = 9
const token_asc = 10
const token_assertion = 11
const token_assignment = 12
const token_attribute = 13
const token_attributes = 14
const token_before = 15
const token_bernoulli = 16
const token_breadth = 17
const token_c = 18
const token_cascade = 19
const token_catalog = 20
const token_catalog_name = 21
const token_chain = 22
const token_chaining = 23
const token_character_set_catalog = 24
const token_character_set_name = 25
const token_character_set_schema = 26
const token_characteristics = 27
const token_characters = 28
const token_class_origin = 29
const token_cobol = 30
const token_collation = 31
const token_collation_catalog = 32
const token_collation_name = 33
const token_collation_schema = 34
const token_columns = 35
const token_column_name = 36
const token_command_function = 37
const token_command_function_code = 38
const token_committed = 39
const token_conditional = 40
const token_condition_number = 41
const token_connection = 42
const token_connection_name = 43
const token_constraint_catalog = 44
const token_constraint_name = 45
const token_constraint_schema = 46
const token_constraints = 47
const token_constructor = 48
const token_continue = 49
const token_cursor_name = 50
const token_data = 51
const token_datetime_interval_code = 52
const token_datetime_interval_precision = 53
const token_defaults = 54
const token_deferrable = 55
const token_deferred = 56
const token_defined = 57
const token_definer = 58
const token_degree = 59
const token_depth = 60
const token_derived = 61
const token_desc = 62
const token_describe_catalog = 63
const token_describe_name = 64
const token_describe_procedure_specific_catalog = 65
const token_describe_procedure_specific_name = 66
const token_describe_procedure_specific_schema = 67
const token_describe_schema = 68
const token_descriptor = 69
const token_diagnostics = 70
const token_dispatch = 71
const token_domain = 72
const token_dynamic_function = 73
const token_dynamic_function_code = 74
const token_encoding = 75
const token_enforced = 76
const token_error = 77
const token_exclude = 78
const token_excluding = 79
const token_expression = 80
const token_final = 81
const token_finish = 82
const token_finish_catalog = 83
const token_finish_name = 84
const token_finish_procedure_specific_catalog = 85
const token_finish_procedure_specific_name = 86
const token_finish_procedure_specific_schema = 87
const token_finish_schema = 88
const token_first = 89
const token_flag = 90
const token_following = 91
const token_format = 92
const token_fortran = 93
const token_found = 94
const token_fulfill = 95
const token_fulfill_catalog = 96
const token_fulfill_name = 97
const token_fulfill_procedure_specific_catalog = 98
const token_fulfill_procedure_specific_name = 99
const token_fulfill_procedure_specific_schema = 100
const token_fulfill_schema = 101
const token_g = 102
const token_general = 103
const token_generated = 104
const token_go = 105
const token_goto = 106
const token_granted = 107
const token_has_pass_through_columns = 108
const token_has_pass_thru_cols = 109
const token_hierarchy = 110
const token_if = 111
const token_ignore = 112
const token_ilike = 113
const token_immediate = 114
const token_immediately = 115
const token_implementation = 116
const token_including = 117
const token_increment = 118
const token_index = 119
const token_initially = 120
const token_input = 121
const token_instance = 122
const token_instantiable = 123
const token_instead = 124
const token_invoker = 125
const token_isolation = 126
const token_is_prunable = 127
const token_k = 128
const token_keep = 129
const token_key = 130
const token_keys = 131
const token_key_member = 132
const token_key_type = 133
const token_last = 134
const token_length = 135
const token_level = 136
const token_locator = 137
const token_m = 138
const token_map = 139
const token_matched = 140
const token_maxvalue = 141
const token_message_length = 142
const token_message_octet_length = 143
const token_message_text = 144
const token_minvalue = 145
const token_more = 146
const token_mumps = 147
const token_name = 148
const token_names = 149
const token_nested = 150
const token_nesting = 151
const token_next = 152
const token_nfc = 153
const token_nfd = 154
const token_nfkc = 155
const token_nfkd = 156
const token_normalized = 157
const token_nullable = 158
const token_nulls = 159
const token_number = 160
const token_object = 161
const token_octets = 162
const token_option = 163
const token_options = 164
const token_ordering = 165
const token_ordinality = 166
const token_others = 167
const token_output = 168
const token_overflow = 169
const token_overriding = 170
const token_p = 171
const token_pad = 172
const token_parameter_mode = 173
const token_parameter_name = 174
const token_parameter_ordinal_position = 175
const token_parameter_specific_catalog = 176
const token_parameter_specific_name = 177
const token_parameter_specific_schema = 178
const token_partial = 179
const token_pascal = 180
const token_pass = 181
const token_passing = 182
const token_past = 183
const token_path = 184
const token_placing = 185
const token_plan = 186
const token_pli = 187
const token_preceding = 188
const token_preserve = 189
const token_prior = 190
const token_private = 191
const token_private_parameters = 192
const token_private_params_s = 193
const token_privileges = 194
const token_prune = 195
const token_public = 196
const token_quotes = 197
const token_read = 198
const token_relative = 199
const token_repeatable = 200
const token_respect = 201
const token_restart = 202
const token_restrict = 203
const token_returned_cardinality = 204
const token_returned_length = 205
const token_returned_octet_length = 206
const token_returned_sqlstate = 207
const token_returning = 208
const token_returns_only_pass_through = 209
const token_ret_only_pass_thru = 210
const token_role = 211
const token_routine = 212
const token_routine_catalog = 213
const token_routine_name = 214
const token_routine_schema = 215
const token_row_count = 216
const token_scalar = 217
const token_scale = 218
const token_schema = 219
const token_schema_name = 220
const token_scope_catalog = 221
const token_scope_name = 222
const token_scope_schema = 223
const token_section = 224
const token_security = 225
const token_self = 226
const token_sequence = 227
const token_serializable = 228
const token_server_name = 229
const token_session = 230
const token_sets = 231
const token_simple = 232
const token_size = 233
const token_source = 234
const token_space = 235
const token_specific_name = 236
const token_start_catalog = 237
const token_start_name = 238
const token_start_procedure_specific_catalog = 239
const token_start_procedure_specific_name = 240
const token_start_procedure_specific_schema = 241
const token_start_schema = 242
const token_state = 243
const token_statement = 244
const token_string = 245
const token_structure = 246
const token_style = 247
const token_subclass_origin = 248
const token_t = 249
const token_table_name = 250
const token_table_semantics = 251
const token_temporary = 252
const token_through = 253
const token_ties = 254
const token_top_level_count = 255
const token_transaction = 256
const token_transaction_active = 257
const token_transactions_committed = 258
const token_transactions_rolled_back = 259
const token_transform = 260
const token_transforms = 261
const token_trigger_catalog = 262
const token_trigger_name = 263
const token_trigger_schema = 264
const token_type = 265
const token_unbounded = 266
const token_uncommitted = 267
const token_unconditional = 268
const token_under = 269
const token_unnamed = 270
const token_usage = 271
const token_user_defined_type_catalog = 272
const token_user_defined_type_code = 273
const token_user_defined_type_name = 274
const token_user_defined_type_schema = 275
const token_utf16 = 276
const token_utf32 = 277
const token_utf8 = 278
const token_view = 279
const token_work = 280
const token_wrapper = 281
const token_write = 282
const token_zone = 283
const token_abs = 284
const token_absent = 285
const token_acos = 286
const token_all = 287
const token_allocate = 288
const token_alter = 289
const token_and = 290
const token_any = 291
const token_any_value = 292
const token_are = 293
const token_array = 294
const token_array_agg = 295
const token_array_max_cardinality = 296
const token_as = 297
const token_asensitive = 298
const token_asin = 299
const token_asymmetric = 300
const token_at = 301
const token_atan = 302
const token_atomic = 303
const token_authorization = 304
const token_avg = 305
const token_begin = 306
const token_begin_frame = 307
const token_begin_partition = 308
const token_between = 309
const token_bigint = 310
const token_binary = 311
const token_blob = 312
const token_boolean = 313
const token_both = 314
const token_btrim = 315
const token_by = 316
const token_call = 317
const token_called = 318
const token_cardinality = 319
const token_cascaded = 320
const token_case = 321
const token_cast = 322
const token_ceil = 323
const token_ceiling = 324
const token_char = 325
const token_char_length = 326
const token_character = 327
const token_character_length = 328
const token_check = 329
const token_classifier = 330
const token_clob = 331
const token_close = 332
const token_coalesce = 333
const token_collate = 334
const token_collect = 335
const token_column = 336
const token_commit = 337
const token_condition = 338
const token_connect = 339
const token_constraint = 340
const token_contains = 341
const token_convert = 342
const token_copy = 343
const token_corr = 344
const token_corresponding = 345
const token_cos = 346
const token_cosh = 347
const token_count = 348
const token_covar_pop = 349
const token_covar_samp = 350
const token_create = 351
const token_cross = 352
const token_cube = 353
const token_cume_dist = 354
const token_current = 355
const token_current_catalog = 356
const token_current_date = 357
const token_current_default_transform_group = 358
const token_current_path = 359
const token_current_role = 360
const token_current_row = 361
const token_current_schema = 362
const token_current_time = 363
const token_current_timestamp = 364
const token_current_transform_group_for_type = 365
const token_current_user = 366
const token_cursor = 367
const token_cycle = 368
const token_date = 369
const token_day = 370
const token_deallocate = 371
const token_dec = 372
const token_decimal = 373
const token_decfloat = 374
const token_declare = 375
const token_default = 376
const token_define = 377
const token_delete = 378
const token_dense_rank = 379
const token_deref = 380
const token_describe = 381
const token_deterministic = 382
const token_disconnect = 383
const token_distinct = 384
const token_double = 385
const token_drop = 386
const token_dynamic = 387
const token_each = 388
const token_element = 389
const token_else = 390
const token_empty = 391
const token_end = 392
const token_end_frame = 393
const token_end_partition = 394
const token_equals = 395
const token_escape = 396
const token_every = 397
const token_except = 398
const token_exec = 399
const token_execute = 400
const token_exists = 401
const token_exp = 402
const token_external = 403
const token_extract = 404
const token_false = 405
const token_fetch = 406
const token_filter = 407
const token_first_value = 408
const token_float = 409
const token_floor = 410
const token_for = 411
const token_foreign = 412
const token_frame_row = 413
const token_free = 414
const token_from = 415
const token_full = 416
const token_function = 417
const token_fusion = 418
const token_get = 419
const token_global = 420
const token_grant = 421
const token_greatest = 422
const token_group = 423
const token_grouping = 424
const token_groups = 425
const token_having = 426
const token_hold = 427
const token_hour = 428
const token_identity = 429
const token_in = 430
const token_indicator = 431
const token_initial = 432
const token_inner = 433
const token_inout = 434
const token_insensitive = 435
const token_insert = 436
const token_int = 437
const token_integer = 438
const token_intersect = 439
const token_intersection = 440
const token_interval = 441
const token_into = 442
const token_is = 443
const token_join = 444
const token_json = 445
const token_json_array = 446
const token_json_arrayagg = 447
const token_json_exists = 448
const token_json_object = 449
const token_json_objectagg = 450
const token_json_query = 451
const token_json_scalar = 452
const token_json_serialize = 453
const token_json_table = 454
const token_json_table_primitive = 455
const token_json_value = 456
const token_lag = 457
const token_language = 458
const token_large = 459
const token_last_value = 460
const token_lateral = 461
const token_lead = 462
const token_leading = 463
const token_least = 464
const token_left = 465
const token_like = 466
const token_like_regex = 467
const token_listagg = 468
const token_ln = 469
const token_local = 470
const token_localtime = 471
const token_localtimestamp = 472
const token_log = 473
const token_log10 = 474
const token_lower = 475
const token_lpad = 476
const token_ltrim = 477
const token_match = 478
const token_match_number = 479
const token_match_recognize = 480
const token_matches = 481
const token_max = 482
const token_member = 483
const token_merge = 484
const token_method = 485
const token_min = 486
const token_minute = 487
const token_mod = 488
const token_modifies = 489
const token_module = 490
const token_month = 491
const token_multiset = 492
const token_national = 493
const token_natural = 494
const token_nchar = 495
const token_nclob = 496
const token_new = 497
const token_no = 498
const token_none = 499
const token_normalize = 500
const token_not = 501
const token_nth_value = 502
const token_ntile = 503
const token_null = 504
const token_nullif = 505
const token_numeric = 506
const token_octet_length = 507
const token_occurrences_regex = 508
const token_of = 509
const token_offset = 510
const token_old = 511
const token_omit = 512
const token_on = 513
const token_one = 514
const token_only = 515
const token_open = 516
const token_or = 517
const token_order = 518
const token_out = 519
const token_outer = 520
const token_over = 521
const token_overlaps = 522
const token_overlay = 523
const token_parameter = 524
const token_partition = 525
const token_pattern = 526
const token_per = 527
const token_percent = 528
const token_percent_rank = 529
const token_percentile_cont = 530
const token_percentile_disc = 531
const token_period = 532
const token_portion = 533
const token_position = 534
const token_position_regex = 535
const token_power = 536
const token_precedes = 537
const token_precision = 538
const token_prepare = 539
const token_primary = 540
const token_procedure = 541
const token_ptf = 542
const token_range = 543
const token_rank = 544
const token_reads = 545
const token_real = 546
const token_recursive = 547
const token_ref = 548
const token_references = 549
const token_referencing = 550
const token_regr_avgx = 551
const token_regr_avgy = 552
const token_regr_count = 553
const token_regr_intercept = 554
const token_regr_r2 = 555
const token_regr_slope = 556
const token_regr_sxx = 557
const token_regr_sxy = 558
const token_regr_syy = 559
const token_release = 560
const token_result = 561
const token_return = 562
const token_returns = 563
const token_revoke = 564
const token_right = 565
const token_rollback = 566
const token_rollup = 567
const token_row = 568
const token_row_number = 569
const token_rows = 570
const token_rpad = 571
const token_rtrim = 572
const token_running = 573
const token_savepoint = 574
const token_scope = 575
const token_scroll = 576
const token_search = 577
const token_second = 578
const token_seek = 579
const token_select = 580
const token_sensitive = 581
const token_session_user = 582
const token_set = 583
const token_show = 584
const token_similar = 585
const token_sin = 586
const token_sinh = 587
const token_skip = 588
const token_smallint = 589
const token_some = 590
const token_specific = 591
const token_specifictype = 592
const token_sql = 593
const token_sqlexception = 594
const token_sqlstate = 595
const token_sqlwarning = 596
const token_sqrt = 597
const token_start = 598
const token_static = 599
const token_stddev_pop = 600
const token_stddev_samp = 601
const token_submultiset = 602
const token_subset = 603
const token_substring = 604
const token_substring_regex = 605
const token_succeeds = 606
const token_sum = 607
const token_symmetric = 608
const token_system = 609
const token_system_time = 610
const token_system_user = 611
const token_table = 612
const token_tablesample = 613
const token_tan = 614
const token_tanh = 615
const token_then = 616
const token_time = 617
const token_timestamp = 618
const token_timezone_hour = 619
const token_timezone_minute = 620
const token_to = 621
const token_trailing = 622
const token_translate = 623
const token_translate_regex = 624
const token_translation = 625
const token_treat = 626
const token_trigger = 627
const token_trim = 628
const token_trim_array = 629
const token_true = 630
const token_truncate = 631
const token_uescape = 632
const token_union = 633
const token_unique = 634
const token_unknown = 635
const token_unnest = 636
const token_update = 637
const token_upper = 638
const token_user = 639
const token_using = 640
const token_vacuum = 641
const token_virtual = 642
const token_analyze = 643
const token_compact = 644
const token_indexes = 645
const token_objects = 646
const token_pages = 647
const token_timeout = 648
const token_value = 649
const token_values = 650
const token_value_of = 651
const token_var_pop = 652
const token_var_samp = 653
const token_varbinary = 654
const token_varchar = 655
const token_varying = 656
const token_versioning = 657
const token_when = 658
const token_whenever = 659
const token_where = 660
const token_width_bucket = 661
const token_window = 662
const token_with = 663
const token_within = 664
const token_without = 665
const token_year = 666
const token_operator_equals = 667
const token_operator_left_paren = 668
const token_operator_right_paren = 669
const token_operator_asterisk = 670
const token_operator_comma = 671
const token_operator_plus = 672
const token_operator_minus = 673
const token_operator_period = 674
const token_operator_solidus = 675
const token_operator_colon = 676
const token_operator_less_than = 677
const token_operator_greater_than = 678
const token_operator_double_pipe = 679
const token_operator_not_equals = 680
const token_operator_bang_equals = 681
const token_operator_double_colon = 682
const token_operator_greater_equals = 683
const token_operator_less_equals = 684
const token_operator_semicolon = 685
const token_operator_question_mark = 686
const token_operator_ilike = 687
const token_operator_period_asterisk = 688
const token_operator_left_paren_asterisk = 689
const token_literal_identifier = 690
const token_literal_string = 691
const token_literal_number = 692
const token_literal_binary = 693
const token_e = 694
const token_limit = 695
const token_is_true = 696
const token_is_false = 697
const token_is_unknown = 698
const token_is_not_true = 699
const token_is_not_false = 700
const token_is_not_unknown = 701
const token_operator_left_bracket = 702
const token_operator_right_bracket = 703
const token_occurrence = 704
const token_sample = 705
const token_operator_returning = 706
const token_operator_on_conflict = 707
const token_operator_do = 708
const token_operator_nothing = 709

// token_labels are the names of the tokens, by their number. A key word is its
// own name, in upper case (see keyword_token).
const token_labels = [
	'',
	'A',
	'ABORT',
	'ABSOLUTE',
	'ACTION',
	'ADA',
	'ADD',
	'ADMIN',
	'AFTER',
	'ALWAYS',
	'ASC',
	'ASSERTION',
	'ASSIGNMENT',
	'ATTRIBUTE',
	'ATTRIBUTES',
	'BEFORE',
	'BERNOULLI',
	'BREADTH',
	'C',
	'CASCADE',
	'CATALOG',
	'CATALOG_NAME',
	'CHAIN',
	'CHAINING',
	'CHARACTER_SET_CATALOG',
	'CHARACTER_SET_NAME',
	'CHARACTER_SET_SCHEMA',
	'CHARACTERISTICS',
	'CHARACTERS',
	'CLASS_ORIGIN',
	'COBOL',
	'COLLATION',
	'COLLATION_CATALOG',
	'COLLATION_NAME',
	'COLLATION_SCHEMA',
	'COLUMNS',
	'COLUMN_NAME',
	'COMMAND_FUNCTION',
	'COMMAND_FUNCTION_CODE',
	'COMMITTED',
	'CONDITIONAL',
	'CONDITION_NUMBER',
	'CONNECTION',
	'CONNECTION_NAME',
	'CONSTRAINT_CATALOG',
	'CONSTRAINT_NAME',
	'CONSTRAINT_SCHEMA',
	'CONSTRAINTS',
	'CONSTRUCTOR',
	'CONTINUE',
	'CURSOR_NAME',
	'DATA',
	'DATETIME_INTERVAL_CODE',
	'DATETIME_INTERVAL_PRECISION',
	'DEFAULTS',
	'DEFERRABLE',
	'DEFERRED',
	'DEFINED',
	'DEFINER',
	'DEGREE',
	'DEPTH',
	'DERIVED',
	'DESC',
	'DESCRIBE_CATALOG',
	'DESCRIBE_NAME',
	'DESCRIBE_PROCEDURE_SPECIFIC_CATALOG',
	'DESCRIBE_PROCEDURE_SPECIFIC_NAME',
	'DESCRIBE_PROCEDURE_SPECIFIC_SCHEMA',
	'DESCRIBE_SCHEMA',
	'DESCRIPTOR',
	'DIAGNOSTICS',
	'DISPATCH',
	'DOMAIN',
	'DYNAMIC_FUNCTION',
	'DYNAMIC_FUNCTION_CODE',
	'ENCODING',
	'ENFORCED',
	'ERROR',
	'EXCLUDE',
	'EXCLUDING',
	'EXPRESSION',
	'FINAL',
	'FINISH',
	'FINISH_CATALOG',
	'FINISH_NAME',
	'FINISH_PROCEDURE_SPECIFIC_CATALOG',
	'FINISH_PROCEDURE_SPECIFIC_NAME',
	'FINISH_PROCEDURE_SPECIFIC_SCHEMA',
	'FINISH_SCHEMA',
	'FIRST',
	'FLAG',
	'FOLLOWING',
	'FORMAT',
	'FORTRAN',
	'FOUND',
	'FULFILL',
	'FULFILL_CATALOG',
	'FULFILL_NAME',
	'FULFILL_PROCEDURE_SPECIFIC_CATALOG',
	'FULFILL_PROCEDURE_SPECIFIC_NAME',
	'FULFILL_PROCEDURE_SPECIFIC_SCHEMA',
	'FULFILL_SCHEMA',
	'G',
	'GENERAL',
	'GENERATED',
	'GO',
	'GOTO',
	'GRANTED',
	'HAS_PASS_THROUGH_COLUMNS',
	'HAS_PASS_THRU_COLS',
	'HIERARCHY',
	'IF',
	'IGNORE',
	'ILIKE',
	'IMMEDIATE',
	'IMMEDIATELY',
	'IMPLEMENTATION',
	'INCLUDING',
	'INCREMENT',
	'INDEX',
	'INITIALLY',
	'INPUT',
	'INSTANCE',
	'INSTANTIABLE',
	'INSTEAD',
	'INVOKER',
	'ISOLATION',
	'IS_PRUNABLE',
	'K',
	'KEEP',
	'KEY',
	'KEYS',
	'KEY_MEMBER',
	'KEY_TYPE',
	'LAST',
	'LENGTH',
	'LEVEL',
	'LOCATOR',
	'M',
	'MAP',
	'MATCHED',
	'MAXVALUE',
	'MESSAGE_LENGTH',
	'MESSAGE_OCTET_LENGTH',
	'MESSAGE_TEXT',
	'MINVALUE',
	'MORE',
	'MUMPS',
	'NAME',
	'NAMES',
	'NESTED',
	'NESTING',
	'NEXT',
	'NFC',
	'NFD',
	'NFKC',
	'NFKD',
	'NORMALIZED',
	'NULLABLE',
	'NULLS',
	'NUMBER',
	'OBJECT',
	'OCTETS',
	'OPTION',
	'OPTIONS',
	'ORDERING',
	'ORDINALITY',
	'OTHERS',
	'OUTPUT',
	'OVERFLOW',
	'OVERRIDING',
	'P',
	'PAD',
	'PARAMETER_MODE',
	'PARAMETER_NAME',
	'PARAMETER_ORDINAL_POSITION',
	'PARAMETER_SPECIFIC_CATALOG',
	'PARAMETER_SPECIFIC_NAME',
	'PARAMETER_SPECIFIC_SCHEMA',
	'PARTIAL',
	'PASCAL',
	'PASS',
	'PASSING',
	'PAST',
	'PATH',
	'PLACING',
	'PLAN',
	'PLI',
	'PRECEDING',
	'PRESERVE',
	'PRIOR',
	'PRIVATE',
	'PRIVATE_PARAMETERS',
	'PRIVATE_PARAMS_S',
	'PRIVILEGES',
	'PRUNE',
	'PUBLIC',
	'QUOTES',
	'READ',
	'RELATIVE',
	'REPEATABLE',
	'RESPECT',
	'RESTART',
	'RESTRICT',
	'RETURNED_CARDINALITY',
	'RETURNED_LENGTH',
	'RETURNED_OCTET_LENGTH',
	'RETURNED_SQLSTATE',
	'RETURNING',
	'RETURNS_ONLY_PASS_THROUGH',
	'RET_ONLY_PASS_THRU',
	'ROLE',
	'ROUTINE',
	'ROUTINE_CATALOG',
	'ROUTINE_NAME',
	'ROUTINE_SCHEMA',
	'ROW_COUNT',
	'SCALAR',
	'SCALE',
	'SCHEMA',
	'SCHEMA_NAME',
	'SCOPE_CATALOG',
	'SCOPE_NAME',
	'SCOPE_SCHEMA',
	'SECTION',
	'SECURITY',
	'SELF',
	'SEQUENCE',
	'SERIALIZABLE',
	'SERVER_NAME',
	'SESSION',
	'SETS',
	'SIMPLE',
	'SIZE',
	'SOURCE',
	'SPACE',
	'SPECIFIC_NAME',
	'START_CATALOG',
	'START_NAME',
	'START_PROCEDURE_SPECIFIC_CATALOG',
	'START_PROCEDURE_SPECIFIC_NAME',
	'START_PROCEDURE_SPECIFIC_SCHEMA',
	'START_SCHEMA',
	'STATE',
	'STATEMENT',
	'STRING',
	'STRUCTURE',
	'STYLE',
	'SUBCLASS_ORIGIN',
	'T',
	'TABLE_NAME',
	'TABLE_SEMANTICS',
	'TEMPORARY',
	'THROUGH',
	'TIES',
	'TOP_LEVEL_COUNT',
	'TRANSACTION',
	'TRANSACTION_ACTIVE',
	'TRANSACTIONS_COMMITTED',
	'TRANSACTIONS_ROLLED_BACK',
	'TRANSFORM',
	'TRANSFORMS',
	'TRIGGER_CATALOG',
	'TRIGGER_NAME',
	'TRIGGER_SCHEMA',
	'TYPE',
	'UNBOUNDED',
	'UNCOMMITTED',
	'UNCONDITIONAL',
	'UNDER',
	'UNNAMED',
	'USAGE',
	'USER_DEFINED_TYPE_CATALOG',
	'USER_DEFINED_TYPE_CODE',
	'USER_DEFINED_TYPE_NAME',
	'USER_DEFINED_TYPE_SCHEMA',
	'UTF16',
	'UTF32',
	'UTF8',
	'VIEW',
	'WORK',
	'WRAPPER',
	'WRITE',
	'ZONE',
	'ABS',
	'ABSENT',
	'ACOS',
	'ALL',
	'ALLOCATE',
	'ALTER',
	'AND',
	'ANY',
	'ANY_VALUE',
	'ARE',
	'ARRAY',
	'ARRAY_AGG',
	'ARRAY_MAX_CARDINALITY',
	'AS',
	'ASENSITIVE',
	'ASIN',
	'ASYMMETRIC',
	'AT',
	'ATAN',
	'ATOMIC',
	'AUTHORIZATION',
	'AVG',
	'BEGIN',
	'BEGIN_FRAME',
	'BEGIN_PARTITION',
	'BETWEEN',
	'BIGINT',
	'BINARY',
	'BLOB',
	'BOOLEAN',
	'BOTH',
	'BTRIM',
	'BY',
	'CALL',
	'CALLED',
	'CARDINALITY',
	'CASCADED',
	'CASE',
	'CAST',
	'CEIL',
	'CEILING',
	'CHAR',
	'CHAR_LENGTH',
	'CHARACTER',
	'CHARACTER_LENGTH',
	'CHECK',
	'CLASSIFIER',
	'CLOB',
	'CLOSE',
	'COALESCE',
	'COLLATE',
	'COLLECT',
	'COLUMN',
	'COMMIT',
	'CONDITION',
	'CONNECT',
	'CONSTRAINT',
	'CONTAINS',
	'CONVERT',
	'COPY',
	'CORR',
	'CORRESPONDING',
	'COS',
	'COSH',
	'COUNT',
	'COVAR_POP',
	'COVAR_SAMP',
	'CREATE',
	'CROSS',
	'CUBE',
	'CUME_DIST',
	'CURRENT',
	'CURRENT_CATALOG',
	'CURRENT_DATE',
	'CURRENT_DEFAULT_TRANSFORM_GROUP',
	'CURRENT_PATH',
	'CURRENT_ROLE',
	'CURRENT_ROW',
	'CURRENT_SCHEMA',
	'CURRENT_TIME',
	'CURRENT_TIMESTAMP',
	'CURRENT_TRANSFORM_GROUP_FOR_TYPE',
	'CURRENT_USER',
	'CURSOR',
	'CYCLE',
	'DATE',
	'DAY',
	'DEALLOCATE',
	'DEC',
	'DECIMAL',
	'DECFLOAT',
	'DECLARE',
	'DEFAULT',
	'DEFINE',
	'DELETE',
	'DENSE_RANK',
	'DEREF',
	'DESCRIBE',
	'DETERMINISTIC',
	'DISCONNECT',
	'DISTINCT',
	'DOUBLE',
	'DROP',
	'DYNAMIC',
	'EACH',
	'ELEMENT',
	'ELSE',
	'EMPTY',
	'END',
	'END_FRAME',
	'END_PARTITION',
	'EQUALS',
	'ESCAPE',
	'EVERY',
	'EXCEPT',
	'EXEC',
	'EXECUTE',
	'EXISTS',
	'EXP',
	'EXTERNAL',
	'EXTRACT',
	'FALSE',
	'FETCH',
	'FILTER',
	'FIRST_VALUE',
	'FLOAT',
	'FLOOR',
	'FOR',
	'FOREIGN',
	'FRAME_ROW',
	'FREE',
	'FROM',
	'FULL',
	'FUNCTION',
	'FUSION',
	'GET',
	'GLOBAL',
	'GRANT',
	'GREATEST',
	'GROUP',
	'GROUPING',
	'GROUPS',
	'HAVING',
	'HOLD',
	'HOUR',
	'IDENTITY',
	'IN',
	'INDICATOR',
	'INITIAL',
	'INNER',
	'INOUT',
	'INSENSITIVE',
	'INSERT',
	'INT',
	'INTEGER',
	'INTERSECT',
	'INTERSECTION',
	'INTERVAL',
	'INTO',
	'IS',
	'JOIN',
	'JSON',
	'JSON_ARRAY',
	'JSON_ARRAYAGG',
	'JSON_EXISTS',
	'JSON_OBJECT',
	'JSON_OBJECTAGG',
	'JSON_QUERY',
	'JSON_SCALAR',
	'JSON_SERIALIZE',
	'JSON_TABLE',
	'JSON_TABLE_PRIMITIVE',
	'JSON_VALUE',
	'LAG',
	'LANGUAGE',
	'LARGE',
	'LAST_VALUE',
	'LATERAL',
	'LEAD',
	'LEADING',
	'LEAST',
	'LEFT',
	'LIKE',
	'LIKE_REGEX',
	'LISTAGG',
	'LN',
	'LOCAL',
	'LOCALTIME',
	'LOCALTIMESTAMP',
	'LOG',
	'LOG10',
	'LOWER',
	'LPAD',
	'LTRIM',
	'MATCH',
	'MATCH_NUMBER',
	'MATCH_RECOGNIZE',
	'MATCHES',
	'MAX',
	'MEMBER',
	'MERGE',
	'METHOD',
	'MIN',
	'MINUTE',
	'MOD',
	'MODIFIES',
	'MODULE',
	'MONTH',
	'MULTISET',
	'NATIONAL',
	'NATURAL',
	'NCHAR',
	'NCLOB',
	'NEW',
	'NO',
	'NONE',
	'NORMALIZE',
	'NOT',
	'NTH_VALUE',
	'NTILE',
	'NULL',
	'NULLIF',
	'NUMERIC',
	'OCTET_LENGTH',
	'OCCURRENCES_REGEX',
	'OF',
	'OFFSET',
	'OLD',
	'OMIT',
	'ON',
	'ONE',
	'ONLY',
	'OPEN',
	'OR',
	'ORDER',
	'OUT',
	'OUTER',
	'OVER',
	'OVERLAPS',
	'OVERLAY',
	'PARAMETER',
	'PARTITION',
	'PATTERN',
	'PER',
	'PERCENT',
	'PERCENT_RANK',
	'PERCENTILE_CONT',
	'PERCENTILE_DISC',
	'PERIOD',
	'PORTION',
	'POSITION',
	'POSITION_REGEX',
	'POWER',
	'PRECEDES',
	'PRECISION',
	'PREPARE',
	'PRIMARY',
	'PROCEDURE',
	'PTF',
	'RANGE',
	'RANK',
	'READS',
	'REAL',
	'RECURSIVE',
	'REF',
	'REFERENCES',
	'REFERENCING',
	'REGR_AVGX',
	'REGR_AVGY',
	'REGR_COUNT',
	'REGR_INTERCEPT',
	'REGR_R2',
	'REGR_SLOPE',
	'REGR_SXX',
	'REGR_SXY',
	'REGR_SYY',
	'RELEASE',
	'RESULT',
	'RETURN',
	'RETURNS',
	'REVOKE',
	'RIGHT',
	'ROLLBACK',
	'ROLLUP',
	'ROW',
	'ROW_NUMBER',
	'ROWS',
	'RPAD',
	'RTRIM',
	'RUNNING',
	'SAVEPOINT',
	'SCOPE',
	'SCROLL',
	'SEARCH',
	'SECOND',
	'SEEK',
	'SELECT',
	'SENSITIVE',
	'SESSION_USER',
	'SET',
	'SHOW',
	'SIMILAR',
	'SIN',
	'SINH',
	'SKIP',
	'SMALLINT',
	'SOME',
	'SPECIFIC',
	'SPECIFICTYPE',
	'SQL',
	'SQLEXCEPTION',
	'SQLSTATE',
	'SQLWARNING',
	'SQRT',
	'START',
	'STATIC',
	'STDDEV_POP',
	'STDDEV_SAMP',
	'SUBMULTISET',
	'SUBSET',
	'SUBSTRING',
	'SUBSTRING_REGEX',
	'SUCCEEDS',
	'SUM',
	'SYMMETRIC',
	'SYSTEM',
	'SYSTEM_TIME',
	'SYSTEM_USER',
	'TABLE',
	'TABLESAMPLE',
	'TAN',
	'TANH',
	'THEN',
	'TIME',
	'TIMESTAMP',
	'TIMEZONE_HOUR',
	'TIMEZONE_MINUTE',
	'TO',
	'TRAILING',
	'TRANSLATE',
	'TRANSLATE_REGEX',
	'TRANSLATION',
	'TREAT',
	'TRIGGER',
	'TRIM',
	'TRIM_ARRAY',
	'TRUE',
	'TRUNCATE',
	'UESCAPE',
	'UNION',
	'UNIQUE',
	'UNKNOWN',
	'UNNEST',
	'UPDATE',
	'UPPER',
	'USER',
	'USING',
	'VACUUM',
	'VIRTUAL',
	'ANALYZE',
	'COMPACT',
	'INDEXES',
	'OBJECTS',
	'PAGES',
	'TIMEOUT',
	'VALUE',
	'VALUES',
	'VALUE_OF',
	'VAR_POP',
	'VAR_SAMP',
	'VARBINARY',
	'VARCHAR',
	'VARYING',
	'VERSIONING',
	'WHEN',
	'WHENEVER',
	'WHERE',
	'WIDTH_BUCKET',
	'WINDOW',
	'WITH',
	'WITHIN',
	'WITHOUT',
	'YEAR',
	'OPERATOR_EQUALS',
	'OPERATOR_LEFT_PAREN',
	'OPERATOR_RIGHT_PAREN',
	'OPERATOR_ASTERISK',
	'OPERATOR_COMMA',
	'OPERATOR_PLUS',
	'OPERATOR_MINUS',
	'OPERATOR_PERIOD',
	'OPERATOR_SOLIDUS',
	'OPERATOR_COLON',
	'OPERATOR_LESS_THAN',
	'OPERATOR_GREATER_THAN',
	'OPERATOR_DOUBLE_PIPE',
	'OPERATOR_NOT_EQUALS',
	'OPERATOR_BANG_EQUALS',
	'OPERATOR_DOUBLE_COLON',
	'OPERATOR_GREATER_EQUALS',
	'OPERATOR_LESS_EQUALS',
	'OPERATOR_SEMICOLON',
	'OPERATOR_QUESTION_MARK',
	'OPERATOR_ILIKE',
	'OPERATOR_PERIOD_ASTERISK',
	'OPERATOR_LEFT_PAREN_ASTERISK',
	'LITERAL_IDENTIFIER',
	'LITERAL_STRING',
	'LITERAL_NUMBER',
	'LITERAL_BINARY',
	'E',
	'LIMIT',
	'IS_TRUE',
	'IS_FALSE',
	'IS_UNKNOWN',
	'IS_NOT_TRUE',
	'IS_NOT_FALSE',
	'IS_NOT_UNKNOWN',
	'OPERATOR_LEFT_BRACKET',
	'OPERATOR_RIGHT_BRACKET',
	'OCCURRENCE',
	'SAMPLE',
	'OPERATOR_RETURNING',
	'OPERATOR_ON_CONFLICT',
	'OPERATOR_DO',
	'OPERATOR_NOTHING',
]

// non_reserved_word_names are the key words that are a <non-reserved word>, so
// they can also be a name (see Parser.identifier).
//
// ISO/IEC 9075-2:2023, 5.2, <token> and <separator>
const non_reserved_word_names = [
	'A',
	'ABORT',
	'ABSOLUTE',
	'ACTION',
	'ADA',
	'ADD',
	'ADMIN',
	'AFTER',
	'ALWAYS',
	'ANALYZE',
	'ASC',
	'ASSERTION',
	'ASSIGNMENT',
	'ATTRIBUTE',
	'ATTRIBUTES',
	'BEFORE',
	'BERNOULLI',
	'BREADTH',
	'C',
	'CASCADE',
	'CATALOG',
	'CATALOG_NAME',
	'CHAIN',
	'CHAINING',
	'CHARACTER_SET_CATALOG',
	'CHARACTER_SET_NAME',
	'CHARACTER_SET_SCHEMA',
	'CHARACTERISTICS',
	'CHARACTERS',
	'CLASS_ORIGIN',
	'COBOL',
	'COLLATION',
	'COLLATION_CATALOG',
	'COLLATION_NAME',
	'COLLATION_SCHEMA',
	'COLUMNS',
	'COLUMN_NAME',
	'COMMAND_FUNCTION',
	'COMMAND_FUNCTION_CODE',
	'COMMITTED',
	'COMPACT',
	'CONDITIONAL',
	'CONDITION_NUMBER',
	'CONNECTION',
	'CONNECTION_NAME',
	'CONSTRAINT_CATALOG',
	'CONSTRAINT_NAME',
	'CONSTRAINT_SCHEMA',
	'CONSTRAINTS',
	'CONSTRUCTOR',
	'CONTINUE',
	'CURSOR_NAME',
	'DATA',
	'DATETIME_INTERVAL_CODE',
	'DATETIME_INTERVAL_PRECISION',
	'DEFAULTS',
	'DEFERRABLE',
	'DEFERRED',
	'DEFINED',
	'DEFINER',
	'DEGREE',
	'DEPTH',
	'DERIVED',
	'DESC',
	'DESCRIBE_CATALOG',
	'DESCRIBE_NAME',
	'DESCRIBE_PROCEDURE_SPECIFIC_CATALOG',
	'DESCRIBE_PROCEDURE_SPECIFIC_NAME',
	'DESCRIBE_PROCEDURE_SPECIFIC_SCHEMA',
	'DESCRIBE_SCHEMA',
	'DESCRIPTOR',
	'DIAGNOSTICS',
	'DISPATCH',
	'DOMAIN',
	'DYNAMIC_FUNCTION',
	'DYNAMIC_FUNCTION_CODE',
	'ENCODING',
	'ENFORCED',
	'ERROR',
	'EXCLUDE',
	'EXCLUDING',
	'EXPRESSION',
	'FINAL',
	'FINISH',
	'FINISH_CATALOG',
	'FINISH_NAME',
	'FINISH_PROCEDURE_SPECIFIC_CATALOG',
	'FINISH_PROCEDURE_SPECIFIC_NAME',
	'FINISH_PROCEDURE_SPECIFIC_SCHEMA',
	'FINISH_SCHEMA',
	'FIRST',
	'FLAG',
	'FOLLOWING',
	'FORMAT',
	'FORTRAN',
	'FOUND',
	'FULFILL',
	'FULFILL_CATALOG',
	'FULFILL_NAME',
	'FULFILL_PROCEDURE_SPECIFIC_CATALOG',
	'FULFILL_PROCEDURE_SPECIFIC_NAME',
	'FULFILL_PROCEDURE_SPECIFIC_SCHEMA',
	'FULFILL_SCHEMA',
	'G',
	'GENERAL',
	'GENERATED',
	'GO',
	'GOTO',
	'GRANTED',
	'HAS_PASS_THROUGH_COLUMNS',
	'HAS_PASS_THRU_COLS',
	'HIERARCHY',
	'IF',
	'IGNORE',
	'ILIKE',
	'IMMEDIATE',
	'IMMEDIATELY',
	'IMPLEMENTATION',
	'INCLUDING',
	'INCREMENT',
	'INDEX',
	'INDEXES',
	'INITIALLY',
	'INPUT',
	'INSTANCE',
	'INSTANTIABLE',
	'INSTEAD',
	'INVOKER',
	'ISOLATION',
	'IS_PRUNABLE',
	'K',
	'KEEP',
	'KEY',
	'KEYS',
	'KEY_MEMBER',
	'KEY_TYPE',
	'LAST',
	'LENGTH',
	'LEVEL',
	'LOCATOR',
	'M',
	'MAP',
	'MATCHED',
	'MAXVALUE',
	'MESSAGE_LENGTH',
	'MESSAGE_OCTET_LENGTH',
	'MESSAGE_TEXT',
	'MINVALUE',
	'MORE',
	'MUMPS',
	'NAME',
	'NAMES',
	'NESTED',
	'NESTING',
	'NEXT',
	'NFC',
	'NFD',
	'NFKC',
	'NFKD',
	'NORMALIZED',
	'NULLABLE',
	'NULLS',
	'NUMBER',
	'OBJECT',
	'OBJECTS',
	'OCCURRENCE',
	'OCTETS',
	'OPTION',
	'OPTIONS',
	'ORDERING',
	'ORDINALITY',
	'OTHERS',
	'OUTPUT',
	'OVERFLOW',
	'OVERRIDING',
	'P',
	'PAD',
	'PAGES',
	'PARAMETER_MODE',
	'PARAMETER_NAME',
	'PARAMETER_ORDINAL_POSITION',
	'PARAMETER_SPECIFIC_CATALOG',
	'PARAMETER_SPECIFIC_NAME',
	'PARAMETER_SPECIFIC_SCHEMA',
	'PARTIAL',
	'PASCAL',
	'PASS',
	'PASSING',
	'PAST',
	'PATH',
	'PLACING',
	'PLAN',
	'PLI',
	'PRECEDING',
	'PRESERVE',
	'PRIOR',
	'PRIVATE',
	'PRIVATE_PARAMETERS',
	'PRIVATE_PARAMS_S',
	'PRIVILEGES',
	'PRUNE',
	'PUBLIC',
	'QUOTES',
	'READ',
	'RELATIVE',
	'REPEATABLE',
	'RESPECT',
	'RESTART',
	'RESTRICT',
	'RETURNED_CARDINALITY',
	'RETURNED_LENGTH',
	'RETURNED_OCTET_LENGTH',
	'RETURNED_SQLSTATE',
	'RETURNING',
	'RETURNS_ONLY_PASS_THROUGH',
	'RET_ONLY_PASS_THRU',
	'ROLE',
	'ROUTINE',
	'ROUTINE_CATALOG',
	'ROUTINE_NAME',
	'ROUTINE_SCHEMA',
	'ROW_COUNT',
	'SAMPLE',
	'SCALAR',
	'SCALE',
	'SCHEMA',
	'SCHEMA_NAME',
	'SCOPE_CATALOG',
	'SCOPE_NAME',
	'SCOPE_SCHEMA',
	'SECTION',
	'SECURITY',
	'SELF',
	'SEQUENCE',
	'SERIALIZABLE',
	'SERVER_NAME',
	'SESSION',
	'SETS',
	'SIMPLE',
	'SIZE',
	'SOURCE',
	'SPACE',
	'SPECIFIC_NAME',
	'START_CATALOG',
	'START_NAME',
	'START_PROCEDURE_SPECIFIC_CATALOG',
	'START_PROCEDURE_SPECIFIC_NAME',
	'START_PROCEDURE_SPECIFIC_SCHEMA',
	'START_SCHEMA',
	'STATE',
	'STATEMENT',
	'STRING',
	'STRUCTURE',
	'STYLE',
	'SUBCLASS_ORIGIN',
	'T',
	'TABLE_NAME',
	'TABLE_SEMANTICS',
	'TEMPORARY',
	'THROUGH',
	'TIES',
	'TIMEOUT',
	'TOP_LEVEL_COUNT',
	'TRANSACTION',
	'TRANSACTION_ACTIVE',
	'TRANSACTIONS_COMMITTED',
	'TRANSACTIONS_ROLLED_BACK',
	'TRANSFORM',
	'TRANSFORMS',
	'TRIGGER_CATALOG',
	'TRIGGER_NAME',
	'TRIGGER_SCHEMA',
	'TYPE',
	'UNBOUNDED',
	'UNCOMMITTED',
	'UNCONDITIONAL',
	'UNDER',
	'UNNAMED',
	'USAGE',
	'USER_DEFINED_TYPE_CATALOG',
	'USER_DEFINED_TYPE_CODE',
	'USER_DEFINED_TYPE_NAME',
	'USER_DEFINED_TYPE_SCHEMA',
	'UTF16',
	'UTF32',
	'UTF8',
	'VACUUM',
	'VIEW',
	'VIRTUAL',
	'WORK',
	'WRAPPER',
	'WRITE',
	'ZONE',
]
