<?php
/**
 * Plugin Name: LPCO Customer Services 2026
 * Description: مركز خدمات العملاء وصفحات مستقلة وإدارة الشكاوى والمقترحات.
 * Version: 5.4.1
 * Requires PHP: 7.4
 * Requires at least: 6.0
 */
if (!defined('ABSPATH')) exit;
define('LPCO_SERVICES_VERSION', '5.4.1');
define('LPCO_SERVICES_FILE', __FILE__);
define('LPCO_SERVICES_DIR', plugin_dir_path(__FILE__));
require_once LPCO_SERVICES_DIR . 'includes/access-control.php';
function lpco2_pages(){ $base = ['services'=>['سياسة البيع ونظام الحسم 2026',''], 'discounts'=>['الحسومات','💰'], 'offers'=>['عروضات مستمرة','🎁'], 'feedback'=>['الشكاوى والمقترحات','💬'], 'accounts-matching'=>['مطابقة الحسابات','📊'], 'digital-platform'=>['المنصة الرقمية','🌐'], 'quality'=>['ضمان الجودة','🛡️'], 'shipping'=>['الشحن المجاني','🚚'], 'sham-cash'=>['الدفع الإلكتروني','💳'], 'returns'=>['المرتجعات','📦']]; return $base + (array)get_option('lpco47_custom_pages',[]);}
function lpco52_remove_quality_phrase(){
 $clean=function($value){return trim((string)preg_replace('/لتجارة\s+الجملة/u','',(string)$value));};
 $options=(array)get_option('lpco2_options',[]);
 if(array_key_exists('quality',$options)){$updated=$clean($options['quality']);if($updated!==$options['quality']){$options['quality']=$updated;update_option('lpco2_options',$options,false);}}
 $sections=(array)get_option('lpco45_sections',[]);
 if(isset($sections['quality'])&&is_array($sections['quality'])){$old=(string)($sections['quality']['intro']??'');$updated=$clean($old);if($updated!==$old){$sections['quality']['intro']=$updated;update_option('lpco45_sections',$sections,false);}}
}
function lpco2_install(){
 $ids=get_option('lpco2_pages',[]); $backup=get_option('lpco4_backup',[]);
 foreach(lpco2_pages() as $slug=>$info){
 $old=get_post($ids[$slug]??0);
 if(isset(get_option('lpco47_custom_pages',[])[$slug])) continue;
 if($old && $old->post_type==='page' && $old->post_status!=='trash'){
 continue; }
 $id=wp_insert_post(['post_type'=>'page','post_status'=>'publish','post_title'=>$info[0],'post_name'=>get_page_by_path($slug)?'lpco-'.$slug:$slug,'post_content'=>$slug==='services'?'[lpco_services]':''],true);
 if(!is_wp_error($id)&&$id)$ids[$slug]=$id;
 } update_option('lpco2_pages',$ids); lpco52_remove_quality_phrase(); lpco_acl_install(); update_option('lpco4_version',LPCO_SERVICES_VERSION);
}
register_activation_hook(__FILE__,'lpco2_install');
add_action('admin_init',function(){if(current_user_can('manage_options')&&get_option('lpco4_version')!==LPCO_SERVICES_VERSION)lpco2_install();});
function lpco2_url($slug){$ids=get_option('lpco2_pages',[]);return !empty($ids[$slug])?get_permalink($ids[$slug]):home_url('/');}
function lpco2_defaults(){return ['qr'=>'','shipping'=>'شحن مجاني لكافة المحافظات السورية','company1'=>'شركة عودة','company2'=>'شركة ابن الوليد','quality'=>'','returns'=>'الاسترجاع للمنتجات المخالفة لمعايير الجودة فقط.','payment'=>'تأكيد الدفعات بشكل نظامي بإيصال رسمي أو تحويل مصرفي.','discounts'=>'','offers'=>'','zero'=>'https://www.facebook.com/share/1Pjpo5tqbw/','deli'=>'https://www.facebook.com/share/1Fc8KTSaGW/','yumor'=>'https://www.facebook.com/share/1C85cNH3ar/','site'=>'https://lpco-llc.com'];}
function lpco2_options(){return wp_parse_args(get_option('lpco2_options',[]),lpco2_defaults());}
add_action('init',function(){register_post_type('lpco_feedback',['label'=>'الشكاوى والمقترحات','public'=>false,'show_ui'=>true,'show_in_menu'=>'lpco2','show_in_rest'=>false,'supports'=>['title','editor'],'capability_type'=>'post','map_meta_cap'=>false,'capabilities'=>array_fill_keys(['edit_post','read_post','delete_post','edit_posts','edit_others_posts','publish_posts','read_private_posts','delete_posts','delete_private_posts','delete_published_posts','delete_others_posts','edit_private_posts','edit_published_posts','create_posts'],'manage_options')]);});
add_action('admin_menu',function(){add_menu_page('LPCO','LPCO','manage_options','lpco2','lpco4_admin','dashicons-store');});
add_action('admin_init',function(){register_setting('lpco2','lpco2_options',['sanitize_callback'=>function($v){$out=lpco2_defaults();foreach($out as $k=>$x){if(isset($v[$k])&&is_string($v[$k]))$out[$k]=in_array($k,['qr','zero','deli','yumor','site'],true)?esc_url_raw($v[$k],['http','https']):wp_kses_post($v[$k]);}return $out;}]);});
function lpco2_admin(){if(!current_user_can('manage_options'))return;$o=lpco2_options();$labels=['qr'=>'رابط باركود بديل (فارغ = الصورة الأصلية)','shipping'=>'سياسة الشحن','company1'=>'شركة الشحن الأولى','company2'=>'شركة الشحن الثانية','quality'=>'ضمان الجودة','returns'=>'الاسترجاع','payment'=>'تأكيد الدفعات','discounts'=>'الحسومات','offers'=>'العروض','zero'=>'ZERO MISS','deli'=>'DELI','yumor'=>'يومور','site'=>'الموقع الرسمي'];echo '<div class="wrap" dir="rtl"><h1>إدارة خدمات LPCO</h1><p>تحقق من رمز الدفع والمستفيد قبل النشر للعملاء.</p>';if(get_option('lpco2_conflicts'))echo '<p>بعض الروابط كانت مستخدمة؛ تم إنشاء صفحات جديدة دون تعديل الصفحات القديمة.</p>';echo '<ul>';foreach(lpco2_pages() as $s=>$i)echo '<li><a href="'.esc_url(lpco2_url($s)).'">'.esc_html($i[0]).'</a></li>';echo '</ul><form action="options.php" method="post">';settings_fields('lpco2');foreach($labels as $k=>$label){echo '<p><label>'.esc_html($label).'<br><textarea class="large-text" rows="2" name="lpco2_options['.esc_attr($k).']">'.esc_textarea($o[$k]).'</textarea></label></p>';}submit_button();echo '</form></div>';}
add_action('add_meta_boxes',function(){
 add_meta_box('lpco2_status','حالة المعالجة والرد الداخلي',function($p){
  wp_nonce_field('lpco2_status','lpco2_status_nonce');
  $s=get_post_meta($p->ID,'lpco_status',true)?:'new';
  echo '<select name="lpco_status">';
  foreach(['new'=>'جديد','review'=>'قيد المعالجة','closed'=>'مغلق'] as $k=>$v)echo '<option value="'.$k.'" '.selected($s,$k,false).'>'.$v.'</option>';
  echo '</select><p><textarea name="lpco_reply" rows="4" style="width:100%">'.esc_textarea(get_post_meta($p->ID,'lpco_reply',true)).'</textarea></p><p>الرد داخلي ولا يرسل تلقائياً للعميل.</p>';
 },'lpco_feedback');
 add_meta_box('lpco51_attachment','الصورة المرفقة',function($p){
  $mime=(string)get_post_meta($p->ID,'lpco_attachment_mime',true);
  $name=(string)get_post_meta($p->ID,'lpco_attachment_name',true);
  $size=absint(get_post_meta($p->ID,'lpco_attachment_size',true));
  if($mime===''||get_post_meta($p->ID,'lpco_attachment_data',true)===''){echo '<p>لا توجد صورة مرفقة.</p>';return;}
  $url=wp_nonce_url(admin_url('admin-post.php?action=lpco51_feedback_image&id='.(int)$p->ID),'lpco51_feedback_image_'.(int)$p->ID);
  echo '<p><a href="'.esc_url($url).'" target="_blank" rel="noopener"><img src="'.esc_url($url).'" alt="الصورة المرفقة" style="display:block;max-width:100%;height:auto"></a></p>';
  echo '<p>'.esc_html($name).' — '.esc_html(size_format($size)).'</p>';
  echo '<p><a class="button" href="'.esc_url($url).'" target="_blank" rel="noopener">فتح الصورة بالحجم الكامل</a></p>';
 },'lpco_feedback','normal','default');
});
add_action('admin_post_lpco51_feedback_image',function(){
 if(!current_user_can('manage_options'))wp_die('غير مصرح',403);
 $id=absint($_GET['id']??0);check_admin_referer('lpco51_feedback_image_'.$id);
 $post=get_post($id);if(!$post||$post->post_type!=='lpco_feedback')wp_die('الصورة غير متاحة',404);
 $encoded=(string)get_post_meta($id,'lpco_attachment_data',true);$bytes=base64_decode($encoded,true);
 $mime=(string)get_post_meta($id,'lpco_attachment_mime',true);$name=sanitize_file_name((string)get_post_meta($id,'lpco_attachment_name',true));
 if($bytes===false||$mime===''||$name==='')wp_die('الصورة غير متاحة',404);
 nocache_headers();header('X-Content-Type-Options: nosniff');header('Content-Type: '.$mime);header('Content-Disposition: inline; filename="'.$name.'"');header('Content-Length: '.strlen($bytes));echo $bytes;exit;
});
add_action('save_post_lpco_feedback',function($id){if(!current_user_can('manage_options')||!isset($_POST['lpco2_status_nonce'])||!wp_verify_nonce(sanitize_text_field(wp_unslash($_POST['lpco2_status_nonce'])),'lpco2_status'))return;$s=sanitize_key($_POST['lpco_status']??'');if(in_array($s,['new','review','closed'],true))update_post_meta($id,'lpco_status',$s);update_post_meta($id,'lpco_reply',sanitize_textarea_field(wp_unslash($_POST['lpco_reply']??'')));});
function lpco2_submit(){check_admin_referer('lpco2_feedback');if(!empty($_POST['website']))wp_die('تعذر الإرسال.');$kind=sanitize_key($_POST['kind']??'');$types=['complaint'=>'شكوى','suggestion'=>'اقتراح','feedback'=>'ملاحظات'];$fields=[];foreach(['name','shop','phone','invoice','details'] as $k){$v=$_POST[$k]??'';if(!is_string($v))wp_die('بيانات غير صالحة.');$fields[$k]=sanitize_textarea_field(wp_unslash($v));if(strlen($fields[$k])>($k==='details'?12000:400))wp_die('البيانات طويلة جداً.');}if(!isset($types[$kind])||!$fields['name']||!$fields['phone']||!$fields['details'])wp_die('يرجى استكمال البيانات المطلوبة.');$key='lpco2_rate_'.hash_hmac('sha256',$_SERVER['REMOTE_ADDR']??'unknown',wp_salt());if(get_transient($key))wp_die('يرجى الانتظار دقيقة قبل إرسال طلب آخر.');set_transient($key,1,60);$body=$types[$kind]."\nالاسم: ".$fields['name']."\nالمحل: ".$fields['shop']."\nالهاتف: ".$fields['phone']."\nالفاتورة: ".$fields['invoice']."\nالتفاصيل: ".$fields['details'];$id=wp_insert_post(['post_type'=>'lpco_feedback','post_status'=>'private','post_title'=>$types[$kind].' – '.wp_generate_password(8,false,false),'post_content'=>$body],true);if(is_wp_error($id)||!$id)wp_die('تعذر حفظ الطلب.');update_post_meta($id,'lpco_status','new');$token=wp_generate_password(24,false,false);set_transient('lpco2_receipt_'.$token,$id,600);wp_safe_redirect(add_query_arg('lpco_receipt',$token,lpco2_url('feedback')));exit;}
add_action('admin_post_lpco2_feedback','lpco2_submit');add_action('admin_post_nopriv_lpco2_feedback','lpco2_submit');
function lpco2_form(){ $token=sanitize_key($_GET['lpco_receipt']??''); if($token && ctype_alnum($token)){ $id=get_transient('lpco2_receipt_'.($_GET['lpco_receipt']??''));if($id)echo '<p role="status">تم استلام طلبك بنجاح. رقم المرجع: '.absint($id).'</p>'; } ?>
<p>رأيكم يهمنا ورضاكم أولويتنا</p><form method="post" action="<?php echo esc_url(admin_url('admin-post.php')); ?>"><input type="hidden" name="action" value="lpco2_feedback"><?php wp_nonce_field('lpco2_feedback'); ?><div hidden><input name="website" tabindex="-1" autocomplete="off"></div><label>نوع الطلب<select name="kind"><option value="complaint">شكوى</option><option value="suggestion">اقتراح</option><option value="feedback">ملاحظات</option></select></label><label>الاسم الكامل<input name="name" required maxlength="100"></label><label>اسم المحل التجاري<input name="shop" maxlength="100"></label><label>رقم الهاتف<input name="phone" type="tel" required maxlength="50"></label><label>رقم الفاتورة (اختياري)<input name="invoice" maxlength="100"></label><label>التفاصيل<textarea name="details" required maxlength="3000" rows="5"></textarea></label><p>تستخدم البيانات لمعالجة طلبك من الإدارة.</p><button>إرسال الطلب</button></form><?php }
function lpco52_icon_type($item){$url=esc_url_raw((string)($item['icon_url']??''),['http','https']);return (($item['icon_type']??'emoji')==='image'&&$url!=='')?'image':'emoji';}
function lpco52_icon_markup($item,$class='lpco52-icon'){
 $class=sanitize_html_class($class);$emoji=sanitize_text_field($item['emoji']??'');$url=esc_url_raw((string)($item['icon_url']??''),['http','https']);
 if(lpco52_icon_type($item)==='image')return '<span class="'.esc_attr($class).' lpco52-image-icon" aria-hidden="true"><img src="'.esc_url($url).'" alt="" loading="lazy"></span>';
 return '<span class="'.esc_attr($class).'" aria-hidden="true">'.esc_html($emoji).'</span>';
}
function lpco52_offer_highlight($section){
 $enabled=!empty($section['highlight_enabled']);$label=sanitize_text_field($section['highlight_label']??'عرض جديد')?:'عرض جديد';
 $start=sanitize_text_field($section['highlight_start']??'');$end=sanitize_text_field($section['highlight_end']??'');$tz=wp_timezone();$parse=function($value)use($tz){if($value==='')return null;$date=DateTimeImmutable::createFromFormat('Y-m-d\TH:i',$value,$tz);return $date?$date->getTimestamp():null;};
 $now=current_time('timestamp');$start_ts=$parse($start);$end_ts=$parse($end);$active=$enabled&&($start_ts===null||$now>=$start_ts)&&($end_ts===null||$now<=$end_ts);
 return ['active'=>$active,'label'=>$label,'starts_at'=>$start,'ends_at'=>$end];
}
function lpco4_config(){ $saved=get_option('lpco4_config',[]); $out=[]; $i=0; foreach(lpco2_pages() as $k=>$v){$out[$k]=wp_parse_args($saved[$k]??[],['title'=>$v[0],'emoji'=>$v[1],'icon_type'=>'emoji','icon_url'=>'','order'=>++$i,'hidden'=>0]);} return $out; }
function lpco2_render($atts=[]){$s=shortcode_atts(['section'=>'services'],$atts)['section'];if($s!=='services')return get_current_user_id()&&lpco_acl_can_view_page($s)?lpco45_section($s):'';$c=lpco4_config();uasort($c,function($a,$b){return $a['order']<=>$b['order'];});lpco_acl_prime_rules('page',array_keys($c));wp_enqueue_style('lpco4',plugins_url('assets/style.css',__FILE__),[],LPCO_SERVICES_VERSION);ob_start();echo '<div class="lpco4" dir="rtl"><h2>'.esc_html($c['services']['title']).'</h2><nav class="lpco45-grid" style="display:grid!important;grid-template-columns:repeat(3,minmax(0,1fr))!important">';foreach($c as $k=>$v){if($k==='services'||$v['hidden']||!lpco_acl_can_view_page($k))continue;$ids=get_option('lpco2_pages',[]);if(get_post_status(absint($ids[$k]??0))!=='publish')continue;$highlight=$k==='offers'?lpco52_offer_highlight(lpco45_data($k)):['active'=>false,'label'=>''];$class=$highlight['active']?' class="lpco52-offer-active"':'';echo '<a'.$class.' href="'.esc_url(lpco2_url($k)).'">'.lpco52_icon_markup($v).'<strong>'.esc_html($v['title']).'</strong>';if($highlight['active'])echo '<small class="lpco52-new-badge">'.esc_html($highlight['label']).'</small>';echo '</a>';}echo '</nav></div>';return ob_get_clean();}
add_shortcode('lpco_page','lpco2_render');add_shortcode('lpco_services','lpco2_render');
add_shortcode('lpco_feedback_form',function(){ob_start();lpco2_form();return ob_get_clean();});
add_action('admin_menu',function(){add_submenu_page('lpco2','إدارة الصفحات','إدارة الصفحات','manage_options','lpco4-pages','lpco4_admin');},20);
function lpco4_admin(){if(!current_user_can('manage_options'))return; $ids=get_option('lpco2_pages',[]); echo '<div class="wrap" dir="rtl"><h1>إدارة الصفحات</h1><p>عدّل البطاقات هنا، واضغط إدارة المحتوى للكتابة وإرفاق الملفات. يمكنك استخدام إيموجي أو شعار من مكتبة الوسائط أو رابط مباشر.</p><form method="post" action="'.esc_url(admin_url('admin-post.php')).'"><input type="hidden" name="action" value="lpco4_save">';wp_nonce_field('lpco4_save');echo '<table class="widefat striped"><thead><tr><th>الصفحة</th><th>الاسم</th><th>نوع الأيقونة</th><th>الإيموجي</th><th>رابط الشعار</th><th>الترتيب</th><th>إخفاء</th><th>المحتوى</th></tr></thead><tbody>';foreach(lpco4_config() as $k=>$v){$n='cards['.esc_attr($k).']';$id=absint($ids[$k]??0);echo '<tr><td>'.esc_html(lpco2_pages()[$k][0]).'</td><td><input name="'.$n.'[title]" value="'.esc_attr($v['title']).'" required></td><td><select name="'.$n.'[icon_type]"><option value="emoji" '.selected(lpco52_icon_type($v),'emoji',false).'>إيموجي</option><option value="image" '.selected(lpco52_icon_type($v),'image',false).'>صورة شعار</option></select></td><td><input size="5" name="'.$n.'[emoji]" value="'.esc_attr($v['emoji']).'"></td><td><input class="regular-text lpco52-icon-url" name="'.$n.'[icon_url]" value="'.esc_attr($v['icon_url']).'" placeholder="https://..."> <button type="button" class="button lpco52-media">مكتبة الوسائط</button></td><td><input type="number" min="0" max="999" name="'.$n.'[order]" value="'.absint($v['order']).'"></td><td><input type="checkbox" name="'.$n.'[hidden]" value="1" '.checked($v['hidden'],1,false).'></td><td>';if($id){echo '<a class="button" href="'.esc_url(admin_url('admin.php?page=lpco4-content&section='.$k)).'">إدارة المحتوى</a> | <a href="'.esc_url(get_edit_post_link($id,'raw')).'">تحرير</a> | <a href="'.esc_url(get_permalink($id)).'">عرض</a>';if(defined('ELEMENTOR_VERSION'))echo ' | <a href="'.esc_url(admin_url('post.php?post='.$id.'&action=elementor')).'">Elementor</a>';}echo '</td></tr>';}echo '</tbody></table>';submit_button();echo '</form>'; lpco47_add_ui(); echo '<p>نموذج الشكاوى اختياري: <code>[lpco_feedback_form]</code></p><p>مركز الخدمات: <code>[lpco_services]</code></p></div>';?><script>jQuery(function($){$('.lpco52-media').on('click',function(){const input=$(this).siblings('.lpco52-icon-url');const frame=wp.media({title:'اختيار شعار',library:{type:'image'},multiple:false,button:{text:'استخدام الشعار'}});frame.on('select',function(){input.val(frame.state().get('selection').first().toJSON().url);});frame.open();});});</script><?php }
add_action('admin_enqueue_scripts',function(){if(($_GET['page']??'')==='lpco4-pages'&&current_user_can('manage_options')){wp_enqueue_media();wp_enqueue_script('jquery');}});
add_action('admin_post_lpco4_save',function(){if(!current_user_can('manage_options'))wp_die('غير مصرح');check_admin_referer('lpco4_save');$out=lpco4_config();foreach($out as $k=>$v){$x=$_POST['cards'][$k]??null;if(!is_array($x))continue;$type=($x['icon_type']??'emoji')==='image'?'image':'emoji';$out[$k]=['title'=>sanitize_text_field(wp_unslash($x['title']??$v['title']))?:$v['title'],'emoji'=>sanitize_text_field(wp_unslash($x['emoji']??'')),'icon_type'=>$type,'icon_url'=>esc_url_raw(wp_unslash($x['icon_url']??''),['http','https']),'order'=>min(999,absint($x['order']??0)),'hidden'=>!empty($x['hidden'])?1:0];}update_option('lpco4_config',$out,false);wp_safe_redirect(admin_url('admin.php?page=lpco4-pages'));exit;});

add_action('admin_menu',function(){add_submenu_page('lpco2','إدارة المحتوى','إدارة المحتوى','manage_options','lpco4-content','lpco41_content');},21);
add_action('admin_enqueue_scripts',function($hook){if(isset($_GET['page']) && $_GET['page']==='lpco4-content' && current_user_can('manage_options')){wp_enqueue_media();wp_enqueue_script('jquery');}});
function lpco41_content(){
 if(!current_user_can('manage_options'))return;
 $pages=lpco4_config(); $ids=get_option('lpco2_pages',[]); $key=sanitize_key($_GET['section']??'discounts');
 if(!isset($pages[$key]))$key='discounts';
 $id=absint($ids[$key]??0); $post=get_post($id);
 echo '<div class="wrap" dir="rtl"><h1>إدارة محتوى صفحات LPCO</h1><p><a href="'.esc_url(admin_url('admin.php?page=lpco4-pages')).'">إدارة الأسماء والإيموجي والترتيب</a></p><form method="get"><input type="hidden" name="page" value="lpco4-content"><label>اختر الصفحة <select name="section">';
 foreach($pages as $k=>$v)echo '<option value="'.esc_attr($k).'" '.selected($key,$k,false).'>'.esc_html($v['title']).'</option>';
 echo '</select></label> <button class="button">فتح الصفحة</button></form>';
 if(!$post || $post->post_type!=='page'||!current_user_can('edit_post',$id)){echo '<p>الصفحة غير متاحة للتحرير.</p></div>';return;}
 if(isset($_GET['saved']))echo '<div class="notice notice-success"><p>تم حفظ المحتوى.</p></div>';
 if(isset($_GET['access_saved']))echo '<div class="notice notice-success"><p>تم حفظ صلاحيات مشاهدة الصفحة.</p></div>';
 if(isset($_GET['deleted']))echo '<div class="notice notice-success"><p>تم حذف المحتوى من الصفحة.</p></div>';
 echo '<h2>'.esc_html($pages[$key]['title']).'</h2><p><a href="'.esc_url(get_permalink($id)).'" target="_blank" rel="noopener">عرض الصفحة</a> | <a href="'.esc_url(get_edit_post_link($id,'raw')).'">محرر WordPress</a>';
 if(defined('ELEMENTOR_VERSION'))echo ' | <a href="'.esc_url(admin_url('post.php?post='.$id.'&action=elementor')).'">Elementor</a>';
 echo '</p>';
 if(get_post_meta($id,'_elementor_edit_mode',true)==='builder'){echo '<div class="notice notice-warning"><p>هذه الصفحة مصممة باستخدام Elementor. استخدم محرر Elementor للمحتوى العام، واستخدم العناصر المحمية أدناه للمحتوى المخصص للزبائن.</p></div>';if($key!=='services')lpco_acl_render_items_admin($key);echo '</div>';return;}
 if($key!=='services')lpco_acl_render_items_admin($key);
 echo '<details class="lpco-general-editor"><summary><strong>محتوى الصفحة العام</strong><span>فتح محرر WordPress التقليدي</span></summary><div class="lpco-general-editor-body">';
 echo '<form method="post" action="'.esc_url(admin_url('admin-post.php')).'"><input type="hidden" name="action" value="lpco41_save_content"><input type="hidden" name="section" value="'.esc_attr($key).'">';wp_nonce_field('lpco41_content_'.$id);
 echo '<p>أضف الملفات أو النصوص حسب رغبتك. الملفات المرفوعة إلى مكتبة الوسائط قد تكون عامة.</p><p>';
 foreach(['pdf'=>'إضافة PDF','word'=>'إضافة Word','image'=>'إضافة صورة','video'=>'إضافة فيديو'] as $type=>$label)echo '<button type="button" class="button lpco41-media" data-kind="'.esc_attr($type).'">'.esc_html($label).'</button> ';
 echo '</p>';
 wp_editor($post->post_content,'lpco41editor',['textarea_name'=>'content','media_buttons'=>true,'textarea_rows'=>16,'tinymce'=>true,'quicktags'=>true]);
 if($key==='services')echo '<p>لعرض البطاقات الرئيسية استخدم <code>[lpco_services]</code>.</p>';
 if($key==='feedback')echo '<p>لإضافة نموذج الشكاوى اختيارياً: <code>[lpco_feedback_form]</code>.</p>';
 submit_button('حفظ التغييرات');echo '</form></div></details></div>';
 ?>
 <script>jQuery(function($){$('.lpco41-media').on('click',function(){var kind=$(this).data('kind'),types={pdf:'application/pdf',word:['application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document'],image:'image',video:'video'};var frame=wp.media({title:$(this).text(),library:{type:types[kind]},multiple:false,button:{text:'إدراج في المحتوى'}});frame.on('select',function(){var a=frame.state().get('selection').first().toJSON();var link=$('<a>').attr('href',a.url).text(a.title||a.filename||'تحميل الملف');var node=kind==='image'?$('<img>').attr({src:a.url,alt:a.alt||''}):link;var html=$('<p>').append(node).prop('outerHTML');var ed=window.tinymce&&tinymce.get('lpco41editor');if(ed&&!ed.isHidden()){ed.insertContent(html);}else{var t=document.getElementById('lpco41editor'),start=t.selectionStart,end=t.selectionEnd;t.value=t.value.slice(0,start)+html+t.value.slice(end);t.focus();t.selectionStart=t.selectionEnd=start+html.length;}});frame.open();});});</script>
 <?php
}
add_action('admin_post_lpco41_save_content',function(){
 if(!current_user_can('manage_options'))wp_die('غير مصرح');
 $key=sanitize_key($_POST['section']??'');$ids=get_option('lpco2_pages',[]);$pages=lpco4_config();$id=absint($ids[$key]??0);$p=get_post($id);
 if(!isset($pages[$key])||!$p||$p->post_type!=='page'||!current_user_can('edit_post',$id))wp_die('صفحة غير صالحة');
 check_admin_referer('lpco41_content_'.$id);
 if(get_post_meta($id,'_elementor_edit_mode',true)==='builder')wp_die('استخدم Elementor لتحرير هذه الصفحة.');
 if(!isset($_POST['content'])||!is_string($_POST['content']))wp_die('محتوى غير صالح');
 $content=wp_unslash($_POST['content']);if(!current_user_can('unfiltered_html'))$content=wp_kses_post($content);
 $result=wp_update_post(wp_slash(['ID'=>$id,'post_content'=>$content]),true);if(is_wp_error($result)||!$result)wp_die('تعذر حفظ المحتوى');
 wp_safe_redirect(admin_url('admin.php?page=lpco4-content&section='.$key.'&saved=1'));exit;
});

// PDF previews are generated on display; saved content is never rewritten.
function lpco42_pdf_markup($url){
 $url=esc_url($url,['http','https']);if(!$url)return '';
 return '<span class="lpco42-pdf" dir="rtl"><span class="lpco42-pages"></span><span class="lpco42-status" role="status">جارٍ تحميل المستند…</span><a class="lpco42-download" href="'.$url.'" download>تحميل ملف PDF ↓</a></span>';
}
add_action('wp_enqueue_scripts',function(){if(!is_page())return;$ids=array_map('absint',(array)get_option('lpco2_pages',[]));if(!in_array(get_queried_object_id(),$ids,true))return;wp_enqueue_style('lpco42-pdf',plugins_url('assets/pdf-view.css',__FILE__),[],LPCO_SERVICES_VERSION);wp_enqueue_script('lpco42-pdf',plugins_url('assets/pdf-view.js',__FILE__),[],LPCO_SERVICES_VERSION,true);});
add_filter('the_content',function($content){
 if(is_admin()||!is_page()||!in_the_loop()||!is_main_query())return $content;
 $ids=array_map('absint',(array)get_option('lpco2_pages',[]));if(!in_array(get_queried_object_id(),$ids,true))return $content;
 $seen=[];return preg_replace_callback('~<a\b[^>]*\bhref\s*=\s*(["\x27])([^"\x27]+)\1[^>]*>.*?</a>~is',function($m)use(&$seen){$url=html_entity_decode($m[2],ENT_QUOTES,'UTF-8');$path=wp_parse_url($url,PHP_URL_PATH);if(!is_string($path)||!preg_match('/\.pdf$/i',$path)||isset($seen[$url]))return $m[0];$seen[$url]=true;return lpco42_pdf_markup($url) ?: $m[0];},$content);
},99);

function lpco45_defaults($key){
 $o=lpco2_options();$r=[];
 $make=function($title,$emoji='',$desc='',$url='',$image=''){return compact('title','emoji','desc','url','image')+['icon_type'=>'emoji','icon_url'=>''];};
 switch($key){
 case 'shipping': $r=[$make($o['company1'],'🚚','خدمات الشحن والتوصيل'),$make($o['company2'],'🚚','خدمات الشحن والتوصيل')];break;
 case 'digital-platform':foreach(['zero'=>'ZERO MISS','deli'=>'DELI','yumor'=>'يومور','site'=>'LPCO LLC'] as $k=>$v)$r[]=$make($v,$k==='site'?'🌐':'📘',$k==='site'?'الموقع الإلكتروني الرسمي':'صفحتنا على فيسبوك',$o[$k]?:lpco2_defaults()[$k]);break;
 case 'sham-cash':$r=[$make('SHAM CASH','💳','امسح الرمز باستخدام تطبيق شام كاش وتحقق من المستفيد والمبلغ قبل التحويل.','',$o['qr']?:plugins_url('assets/sham-cash.jpeg',__FILE__))];break;
 }return $r;
}
function lpco45_data($key){$all=get_option('lpco45_sections',[]);$o=lpco2_options();$base=['intro'=>in_array($key,['shipping','quality','discounts','offers','returns'],true)?$o[$key]:($key==='payment-confirmation'?$o['payment']:''),'cards'=>lpco45_defaults($key),'form'=>$key==='feedback'?1:0,'enabled'=>1,'highlight_enabled'=>0,'highlight_label'=>'عرض جديد','highlight_start'=>'','highlight_end'=>''];return isset($all[$key])&&is_array($all[$key])?wp_parse_args($all[$key],$base):$base;}
function lpco45_section($key,$skip_form=false){if(!isset(lpco2_pages()[$key])&&!in_array($key,['returns','payment-confirmation'],true))return ''; $d=lpco45_data($key);if(empty($d['enabled']))return '';$offer=$key==='offers'?lpco52_offer_highlight($d):['active'=>false];$classes='lpco45-section'.($key==='sham-cash'?' lpco49-sham-cash':'').(!empty($offer['active'])?' lpco52-offers-page-active':'');ob_start();echo '<section class="'.esc_attr($classes).'" dir="rtl">';if($d['intro']!=='')echo wpautop(wp_kses_post($d['intro']));foreach($d['cards'] as $c){echo '<div class="lpco45-card">'.lpco52_icon_markup($c,'lpco45-emoji').'<div><strong>'.esc_html($c['title']).'</strong>';if($c['desc'])echo wpautop(wp_kses_post($c['desc']));if($c['image'])echo '<img loading="lazy" src="'.esc_url($c['image']).'" alt="'.esc_attr($c['title']).'">';if($c['url'])echo '<a class="lpco46-link" href="'.esc_url($c['url']).'" target="_blank" rel="noopener noreferrer">'.($key==='digital-platform'?'زيارة الصفحة':'فتح الرابط').' ↗</a>';echo '</div></div>';}if(!$skip_form&&!empty($d['form'])&&$key==='feedback'){echo '<div class="lpco46-feedback">';lpco2_form();echo '</div>';}echo '</section>';return ob_get_clean();}
add_action('wp_enqueue_scripts',function(){if(is_page()&&in_array(get_queried_object_id(),array_map('absint',(array)get_option('lpco2_pages',[])),true))wp_enqueue_style('lpco4',plugins_url('assets/style.css',__FILE__),[],LPCO_SERVICES_VERSION);});
// Restore missing service output without rewriting user content or Elementor data.
add_filter('the_content',function($content){if(is_admin()||!is_page()||!is_main_query()||!in_the_loop())return $content;$ids=get_option('lpco2_pages',[]);$key=array_search(get_queried_object_id(),array_map('absint',$ids),true);if(!$key)return $content;if($key==='services'){if(strpos($content,'class="lpco4"')===false)return lpco2_render().$content;return $content;}$managed=lpco_acl_render_items_html($key);if(strpos($content,'class="lpco45-section"')!==false)return $content.$managed;$d=lpco45_data($key);if($key==='feedback'&&strpos($content,'name="action" value="lpco2_feedback"')!==false){return lpco45_section($key,true).$content.$managed;}return lpco45_section($key).$content.$managed;},90);
add_action('admin_menu',function(){add_submenu_page('lpco2','إدارة البطاقات الداخلية','إدارة البطاقات الداخلية','manage_options','lpco45-cards','lpco45_admin');},22);
function lpco45_admin(){if(!current_user_can('manage_options'))return;$keys=lpco2_pages();unset($keys['services']);$keys['returns']=['المرتجعات'];$keys['payment-confirmation']=['تأكيد الدفعات'];$key=sanitize_key($_GET['section']??'shipping');if(!isset($keys[$key]))$key='shipping';$d=lpco45_data($key);echo '<div class="wrap" dir="rtl"><h1>إدارة البطاقات الداخلية</h1><form method="get"><input type="hidden" name="page" value="lpco45-cards"><select name="section">';foreach($keys as $k=>$v)echo '<option value="'.esc_attr($k).'" '.selected($key,$k,false).'>'.esc_html($v[0]).'</option>';echo '</select> <button class="button">فتح</button></form><form method="post" action="'.esc_url(admin_url('admin-post.php')).'"><input type="hidden" name="action" value="lpco45_save"><input type="hidden" name="section" value="'.esc_attr($key).'">';wp_nonce_field('lpco45_save');echo '<p><label><input type="checkbox" name="enabled" value="1" '.checked($d['enabled'],1,false).'> إظهار البطاقات والمحتوى الافتراضي</label></p>';if($key==='feedback')echo '<p><label><input type="checkbox" name="form" value="1" '.checked($d['form'],1,false).'> إظهار نموذج الشكاوى</label></p>';if($key==='offers'){echo '<fieldset style="border:1px solid #dcdcde;background:#fff;padding:14px;margin:16px 0"><legend><strong>تمييز العرض الجديد</strong></legend><p><label><input type="checkbox" name="highlight_enabled" value="1" '.checked($d['highlight_enabled'],1,false).'> تفعيل الشرارة وشارة العرض الجديد</label></p><p><label>نص الشارة <input name="highlight_label" value="'.esc_attr($d['highlight_label']).'" maxlength="40"></label></p><p><label>يبدأ من <input type="datetime-local" name="highlight_start" value="'.esc_attr($d['highlight_start']).'"></label> <label>ينتهي في <input type="datetime-local" name="highlight_end" value="'.esc_attr($d['highlight_end']).'"></label></p><p>اترك التاريخين فارغين ليبقى التمييز فعالاً حتى إلغائه.</p></fieldset>';}wp_editor($d['intro'],'lpco45intro',['textarea_name'=>'intro','textarea_rows'=>5]);echo '<h2>البطاقات (ترتيب العرض من الأعلى للأسفل)</h2><p>لكل عنصر يمكنك اختيار إيموجي أو شعار من مكتبة الوسائط أو رابط صورة مباشر.</p><div id="lpco45rows">';foreach($d['cards'] as $i=>$c)lpco45_row($i,$c);echo '</div><button type="button" class="button" id="lpco45add">+ إضافة بطاقة</button>';submit_button('حفظ التغييرات');echo '</form><template id="lpco45template">';lpco45_row('INDEX',[]);echo '</template></div>'; ?>
<script>document.addEventListener('DOMContentLoaded',()=>{let n=Date.now();const host=document.getElementById('lpco45rows');document.getElementById('lpco45add').onclick=()=>host.insertAdjacentHTML('beforeend',document.getElementById('lpco45template').innerHTML.replace(/INDEX/g,String(n++)));host.addEventListener('click',e=>{const b=e.target.closest('button[data-act]');if(!b)return;const r=b.closest('fieldset');if(b.dataset.act==='remove')r.remove();if(b.dataset.act==='up'&&r.previousElementSibling)host.insertBefore(r,r.previousElementSibling);if(b.dataset.act==='down'&&r.nextElementSibling)host.insertBefore(r.nextElementSibling,r);if(b.dataset.act==='image'||b.dataset.act==='icon'){const f=wp.media({title:b.dataset.act==='icon'?'اختيار شعار':'اختيار صورة محتوى',library:{type:'image'},multiple:false});f.on('select',()=>r.querySelector(b.dataset.act==='icon'?'[data-icon-image]':'[data-image]').value=f.state().get('selection').first().toJSON().url);f.open();}});});</script><?php }
function lpco45_row($i,$c){$n='cards['.esc_attr($i).']';$type=lpco52_icon_type($c);echo '<fieldset style="border:1px solid #ccc;padding:12px;margin:12px 0;background:white"><p><label>الاسم <input class="regular-text" name="'.$n.'[title]" value="'.esc_attr($c['title']??'').'"></label></p><p><label>نوع الأيقونة <select name="'.$n.'[icon_type]"><option value="emoji" '.selected($type,'emoji',false).'>إيموجي</option><option value="image" '.selected($type,'image',false).'>صورة شعار</option></select></label></p><p><label>الإيموجي <input name="'.$n.'[emoji]" value="'.esc_attr($c['emoji']??'').'"></label></p><p><label>رابط الشعار <input class="regular-text" data-icon-image name="'.$n.'[icon_url]" value="'.esc_attr($c['icon_url']??'').'" placeholder="https://..."></label> <button type="button" class="button" data-act="icon">اختيار شعار من الوسائط</button></p><p><label>الوصف <input class="regular-text" name="'.$n.'[desc]" value="'.esc_attr($c['desc']??'').'"></label></p><p><label>الرابط <input class="regular-text" name="'.$n.'[url]" value="'.esc_attr($c['url']??'').'"></label></p><p><label>صورة داخل المحتوى <input class="regular-text" data-image name="'.$n.'[image]" value="'.esc_attr($c['image']??'').'"></label></p>';foreach(['image'=>'اختيار صورة محتوى','up'=>'أعلى','down'=>'أسفل','remove'=>'حذف البطاقة'] as $a=>$l)echo '<button type="button" class="button" data-act="'.$a.'">'.$l.'</button> ';echo '</fieldset>';}
add_action('admin_enqueue_scripts',function(){if(($_GET['page']??'')==='lpco45-cards'&&current_user_can('manage_options'))wp_enqueue_media();});
add_action('admin_post_lpco45_save',function(){if(!current_user_can('manage_options'))wp_die('غير مصرح');check_admin_referer('lpco45_save');$key=sanitize_key($_POST['section']??'');if(!isset(lpco2_pages()[$key])&&!in_array($key,['returns','payment-confirmation'],true))wp_die('صفحة غير صالحة');$date=function($value){$value=sanitize_text_field(wp_unslash($value));return preg_match('/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/',$value)?$value:'';};$all=get_option('lpco45_sections',[]);$d=['intro'=>wp_kses_post(wp_unslash($_POST['intro']??'')),'enabled'=>!empty($_POST['enabled'])?1:0,'form'=>!empty($_POST['form'])?1:0,'highlight_enabled'=>$key==='offers'&&!empty($_POST['highlight_enabled'])?1:0,'highlight_label'=>sanitize_text_field(wp_unslash($_POST['highlight_label']??'عرض جديد'))?:'عرض جديد','highlight_start'=>$date($_POST['highlight_start']??''),'highlight_end'=>$date($_POST['highlight_end']??''),'cards'=>[]];foreach((array)($_POST['cards']??[]) as $c){if(!is_array($c))continue;$r=[];foreach(['title','emoji','desc','url','image','icon_url'] as $k){$v=wp_unslash($c[$k]??'');$r[$k]=in_array($k,['url','image','icon_url'],true)?esc_url_raw($v,['http','https']):($k==='desc'?wp_kses_post($v):sanitize_text_field($v));}$r['icon_type']=($c['icon_type']??'emoji')==='image'?'image':'emoji';if($r['title']!=='')$d['cards'][]=$r;}$all[$key]=$d;update_option('lpco45_sections',$all,false);wp_safe_redirect(admin_url('admin.php?page=lpco45-cards&section='.$key));exit;});

// Explicit restoration preserves existing custom cards and complaint records.
add_action('admin_post_lpco46_restore',function(){
 if(!current_user_can('manage_options'))wp_die('غير مصرح');check_admin_referer('lpco46_restore');
 $all=get_option('lpco45_sections',[]);foreach(['digital-platform','feedback'] as $key){$d=lpco45_data($key);$d['enabled']=1;if($key==='feedback')$d['form']=1;else{foreach(lpco45_defaults($key) as $card){$found=false;foreach($d['cards'] as $old){if($old['title']===$card['title']||($card['url']&&$old['url']===$card['url'])){$found=true;break;}}if(!$found)$d['cards'][]=$card;}}$all[$key]=$d;}update_option('lpco45_sections',$all,false);
 $config=lpco4_config();foreach(['digital-platform','feedback'] as $key)$config[$key]['hidden']=0;update_option('lpco4_config',$config,false);wp_safe_redirect(admin_url('admin.php?page=lpco45-cards&section=digital-platform'));exit;
});
add_action('admin_notices',function(){if(!current_user_can('manage_options')||($_GET['page']??'')!=='lpco45-cards')return;echo '<div class="notice notice-info"><p>استعادة المنصة الرقمية ونموذج الشكاوى مع الحفاظ على البطاقات المضافة.</p><form method="post" action="'.esc_url(admin_url('admin-post.php')).'"><input type="hidden" name="action" value="lpco46_restore">';wp_nonce_field('lpco46_restore');echo '<p><button class="button">استعادة المنصة والشكاوى</button></p></form></div>';});

// Return navigation for managed service pages, including empty pages.
add_filter('the_content', function($content) {
 if (is_admin() || !is_page() || !is_main_query() || !in_the_loop()) return $content;
 $ids = get_option('lpco2_pages', []);
 $key = array_search(get_queried_object_id(), array_map('absint', $ids), true);
 if (!$key || $key === 'services' || empty($ids['services'])) return $content;
 $url = get_permalink(absint($ids['services']));
 if (!$url || strpos($content, 'class="lpco461-back"') !== false) return $content;
 wp_enqueue_style('lpco4', plugins_url('assets/style.css', __FILE__), [], LPCO_SERVICES_VERSION);
 return '<nav class="lpco461-back" dir="rtl" aria-label="الرجوع إلى الخدمات"><a href="'.esc_url($url).'" aria-label="الرجوع إلى مركز الخدمات"><svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 12h14M12 5l7 7-7 7"/></svg></a></nav>'.$content;
}, 120);

// Add or attach pages without deleting or rewriting any existing content.
function lpco47_add_ui(){
 if(!current_user_can('manage_options'))return;
 $ids=array_map('absint',(array)get_option('lpco2_pages',[]));
 echo '<hr><h2>إضافة صفحة جديدة إلى مركز الخدمات</h2>';
 if(isset($_GET['lpco47_added']))echo '<div class="notice notice-success inline"><p>تمت إضافة الصفحة. يمكنك الآن إدارة محتواها وبطاقاتها.</p></div>';
 echo '<form method="post" action="'.esc_url(admin_url('admin-post.php')).'"><input type="hidden" name="action" value="lpco47_add">';wp_nonce_field('lpco47_add');
 echo '<p><label>اسم الصفحة <input name="title" class="regular-text" maxlength="150"></label> <label>الإيموجي <input name="emoji" value="📄" size="8" maxlength="32"></label></p>';
 echo '<p><label>أو اختر صفحة منشورة موجودة <select name="existing"><option value="0">إنشاء صفحة جديدة</option>';
 foreach(get_pages(['post_status'=>'publish']) as $p){if(in_array((int)$p->ID,$ids,true)||!current_user_can('edit_post',$p->ID))continue;echo '<option value="'.absint($p->ID).'">'.esc_html($p->post_title).' (#'.absint($p->ID).')</option>';}
 echo '</select></label></p><p>اترك الاسم فارغاً لاستخدام عنوان الصفحة الموجودة. احفظ ترتيب الصفحات الحالي قبل الإضافة.</p>';submit_button('إضافة صفحة');echo '</form>';
}
add_action('admin_post_lpco47_add',function(){
 if(!current_user_can('manage_options'))wp_die('غير مصرح');check_admin_referer('lpco47_add');
 $title=sanitize_text_field(wp_unslash($_POST['title']??''));$emoji=sanitize_text_field(wp_unslash($_POST['emoji']??''));$id=absint($_POST['existing']??0);
 $ids=(array)get_option('lpco2_pages',[]);$custom=(array)get_option('lpco47_custom_pages',[]);$config=lpco4_config();
 if($id){$p=get_post($id);if(!$p||$p->post_type!=='page'||$p->post_status!=='publish'||!current_user_can('edit_post',$id)||in_array($id,array_map('absint',$ids),true))wp_die('الصفحة غير متاحة أو مضافة مسبقاً.');if($title==='')$title=$p->post_title;}
 else{if($title==='')wp_die('أدخل اسم الصفحة.');$id=wp_insert_post(wp_slash(['post_type'=>'page','post_status'=>'publish','post_title'=>$title,'post_content'=>'']),true);if(is_wp_error($id)||!$id)wp_die('تعذر إنشاء الصفحة.');}
 $key='custom-'.absint($id);$order=0;foreach($config as $v)$order=max($order,(int)$v['order']);
 $custom[$key]=[$title,$emoji];$ids[$key]=$id;$config[$key]=['title'=>$title,'emoji'=>$emoji,'order'=>$order+1,'hidden'=>0];
 update_option('lpco47_custom_pages',$custom,false);update_option('lpco2_pages',$ids,false);update_option('lpco4_config',$config,false);
 wp_safe_redirect(admin_url('admin.php?page=lpco4-pages&lpco47_added=1'));exit;
});

// Versioned, structured REST contract for the Flutter service center.
function lpco50_public_page($key){
 $config=lpco4_config();$ids=(array)get_option('lpco2_pages',[]);
 if($key==='services'||!isset($config[$key])||!empty($config[$key]['hidden']))return null;
 $id=absint($ids[$key]??0);$post=$id?get_post($id):null;
 if(!$post||$post->post_type!=='page'||$post->post_status!=='publish'||$post->post_password!=='')return null;
 return ['key'=>$key,'card'=>$config[$key],'post'=>$post];
}
function lpco50_public_page_by_id($id){
 $id=absint($id);if(!$id)return null;
 foreach((array)get_option('lpco2_pages',[]) as $key=>$page_id){
  if($key==='services'||absint($page_id)!==$id)continue;
  return lpco50_public_page(sanitize_key($key));
 }
 return null;
}
function lpco50_response($data,$status=200){
 $response=new WP_REST_Response($data,$status);
 $response->header('Cache-Control','no-store, no-cache, must-revalidate, max-age=0');
 $response->header('Pragma','no-cache');
 $response->header('Vary','Authorization, Cookie');
 $response->header('X-LPCO-Services-Version',LPCO_SERVICES_VERSION);
 return $response;
}
function lpco50_editor_html($content){
 $content=preg_replace('/\[lpco_feedback_form[^\]]*\]/i','',(string)$content);
 return wp_kses_post(apply_filters('the_content',$content));
}
function lpco50_intro_html($value){
 $value=trim((string)$value);
 return $value===''?'':wp_kses_post(wpautop($value));
}
function lpco50_cards($section){
 $cards=[];
 foreach((array)($section['cards']??[]) as $item){
  if(!is_array($item))continue;
  $title=sanitize_text_field($item['title']??'');if($title==='')continue;
  $cards[]=[
   'title'=>$title,
   'emoji'=>sanitize_text_field($item['emoji']??''),
   'icon_type'=>lpco52_icon_type($item),
   'icon_url'=>esc_url_raw($item['icon_url']??'', ['http','https']),
   'description_html'=>lpco50_intro_html($item['desc']??''),
   'url'=>esc_url_raw($item['url']??'', ['http','https']),
   'image_url'=>esc_url_raw($item['image']??'', ['http','https']),
  ];
 }
 return $cards;
}
function lpco50_assets($html,$cards){
 $assets=[];$seen=[];
 $add=function($type,$url,$title='')use(&$assets,&$seen){
  $url=esc_url_raw(html_entity_decode((string)$url,ENT_QUOTES,'UTF-8'),['http','https']);
  if(!$url||isset($seen[$url]))return;$seen[$url]=true;
  $assets[]=['type'=>$type,'url'=>$url,'proxy_url'=>add_query_arg('url',$url,rest_url('lpco-services/v1/asset')),'title'=>sanitize_text_field($title)];
 };
 if(preg_match_all('~<img\b[^>]*\bsrc\s*=\s*(["\x27])([^"\x27]+)\1[^>]*>~is',$html,$matches,PREG_SET_ORDER)){
  foreach($matches as $match){$alt='';if(preg_match('~\balt\s*=\s*(["\x27])([^"\x27]*)\1~is',$match[0],$a))$alt=$a[2];$add('image',$match[2],$alt);}
 }
 if(preg_match_all('~<a\b[^>]*\bhref\s*=\s*(["\x27])([^"\x27]+)\1[^>]*>(.*?)</a>~is',$html,$matches,PREG_SET_ORDER)){
  foreach($matches as $match){$path=wp_parse_url(html_entity_decode($match[2],ENT_QUOTES,'UTF-8'),PHP_URL_PATH);$file=is_string($path)?wp_check_filetype($path):[];$ext=strtolower((string)($file['ext']??''));if($ext==='')continue;$add($ext==='pdf'?'pdf':'file',$match[2],wp_strip_all_tags($match[3]));}
 }
 foreach($cards as $card){if($card['image_url']!=='')$add('image',$card['image_url'],$card['title']);$path=wp_parse_url($card['url'],PHP_URL_PATH);$file=is_string($path)?wp_check_filetype($path):[];$ext=strtolower((string)($file['ext']??''));if($ext!=='')$add($ext==='pdf'?'pdf':'file',$card['url'],$card['title']);}
 return $assets;
}
function lpco50_feedback_schema($enabled){
 if(!$enabled)return ['enabled'=>false];
 return [
  'enabled'=>true,
  'endpoint'=>rest_url('lpco-services/v1/feedback'),
  'intro'=>'رأيكم يهمنا ورضاكم أولويتنا',
  'privacy'=>'تستخدم البيانات لمعالجة طلبك من الإدارة.',
  'submit_label'=>'إرسال الطلب',
  'success_message'=>'تم استلام طلبك بنجاح.',
  'attachment'=>[
   'enabled'=>true,
   'field'=>'image',
   'max_bytes'=>5*1024*1024,
   'mime_types'=>['image/jpeg','image/png','image/webp'],
  ],
  'kinds'=>[
   ['value'=>'complaint','label'=>'شكوى'],
   ['value'=>'suggestion','label'=>'اقتراح'],
   ['value'=>'feedback','label'=>'ملاحظات'],
  ],
  'fields'=>[
   ['key'=>'name','label'=>'الاسم الكامل','type'=>'text','required'=>true,'max_length'=>100],
   ['key'=>'shop','label'=>'اسم المحل التجاري','type'=>'text','required'=>false,'max_length'=>100],
   ['key'=>'phone','label'=>'رقم الهاتف','type'=>'phone','required'=>true,'max_length'=>50],
   ['key'=>'invoice','label'=>'رقم الفاتورة (اختياري)','type'=>'text','required'=>false,'max_length'=>100],
   ['key'=>'details','label'=>'التفاصيل','type'=>'multiline','required'=>true,'max_length'=>3000],
  ],
 ];
}
function lpco50_page_payload($entry){
 $key=$entry['key'];$card=$entry['card'];$post=$entry['post'];$section=lpco45_data($key);
 $html=lpco50_editor_html($post->post_content);$cards=lpco50_cards($section);
 $version=hash('sha256',$post->post_modified_gmt.'|'.wp_json_encode($card).'|'.wp_json_encode($section).'|'.get_option('lpco_acl_revision',1));
 $highlight=$key==='offers'?lpco52_offer_highlight($section):['active'=>false,'label'=>'','starts_at'=>'','ends_at'=>''];
 $payload=[
  'api_version'=>5,
  'id'=>(int)$post->ID,
  'key'=>$key,
  'slug'=>$post->post_name,
  'title'=>wp_strip_all_tags($card['title']),
  'emoji'=>sanitize_text_field($card['emoji']),
  'icon_type'=>lpco52_icon_type($card),
  'icon_url'=>esc_url_raw($card['icon_url']??'', ['http','https']),
  'order'=>(int)$card['order'],
  'modified_gmt'=>mysql_to_rfc3339($post->post_modified_gmt),
  'content_version'=>$version,
  'layout'=>$key==='sham-cash'?'centered_media':'standard',
  'highlight'=>$highlight,
  'content'=>[
   'html'=>$html,
   'intro_html'=>lpco50_intro_html($section['intro']??''),
   'cards'=>$cards,
   'assets'=>lpco50_assets($html,$cards),
   'form'=>lpco50_feedback_schema($key==='feedback'&&!empty($section['form'])&&!empty($section['enabled'])),
  ],
  ];
 return lpco_acl_merge_page_payload($payload,$key);
}
function lpco50_directory(){
 $config=lpco4_config();uasort($config,function($a,$b){return (int)$a['order']<=>(int)$b['order'];});lpco_acl_prime_rules('page',array_keys($config));$pages=[];
 foreach($config as $key=>$unused){
  if($key!=='services'&&!lpco_acl_can_view_page($key))continue;$entry=lpco50_public_page($key);if(!$entry)continue;$card=$entry['card'];$post=$entry['post'];$section=lpco45_data($key);
  $version=hash('sha256',$post->post_modified_gmt.'|'.wp_json_encode($card).'|'.wp_json_encode($section).'|'.get_option('lpco_acl_revision',1));
   $highlight=$key==='offers'?lpco52_offer_highlight($section):['active'=>false,'label'=>'','starts_at'=>'','ends_at'=>''];
   $pages[]=[
   'id'=>(int)$post->ID,'key'=>$key,'slug'=>$post->post_name,'title'=>wp_strip_all_tags($card['title']),
    'emoji'=>sanitize_text_field($card['emoji']),'icon_type'=>lpco52_icon_type($card),'icon_url'=>esc_url_raw($card['icon_url']??'', ['http','https']),'highlight'=>$highlight,'order'=>(int)$card['order'],'url'=>get_permalink($post),
   'detail_url'=>rest_url('lpco-services/v1/pages/'.(int)$post->ID),'modified_gmt'=>mysql_to_rfc3339($post->post_modified_gmt),'content_version'=>$version,
  ];
 }
 return lpco50_response(['api_version'=>5,'access_revision'=>(int)get_option('lpco_acl_revision',1),'columns'=>3,'pages'=>$pages]);
}
function lpco50_page_detail(WP_REST_Request $request){
 $identifier=(string)$request['identifier'];
 $entry=ctype_digit($identifier)?lpco50_public_page_by_id((int)$identifier):lpco50_public_page(sanitize_key($identifier));
 if(!$entry||!lpco_acl_can_view_page($entry['key']))return new WP_Error('lpco_service_not_found','صفحة الخدمة غير متاحة.',['status'=>404]);
 return lpco50_response(lpco50_page_payload($entry));
}
function lpco50_local_asset_path($url){
 $url=esc_url_raw((string)$url,['http','https']);if(!$url)return null;
 $url_host=strtolower((string)wp_parse_url($url,PHP_URL_HOST));$home_host=strtolower((string)wp_parse_url(home_url('/'),PHP_URL_HOST));
 if($url_host===''||$url_host!==$home_host)return null;
 $url_path=rawurldecode((string)wp_parse_url($url,PHP_URL_PATH));
 $roots=[];$uploads=wp_upload_dir();
 if(empty($uploads['error']))$roots[]=['url'=>(string)wp_parse_url($uploads['baseurl'],PHP_URL_PATH),'dir'=>$uploads['basedir']];
 $roots[]=['url'=>(string)wp_parse_url(plugins_url('assets/',__FILE__),PHP_URL_PATH),'dir'=>plugin_dir_path(__FILE__).'assets'];
 foreach($roots as $root){
  $prefix=rtrim(rawurldecode($root['url']),'/').'/';if(strpos($url_path,$prefix)!==0)continue;
  $relative=ltrim(substr($url_path,strlen($prefix)),'/');if($relative===''||strpos($relative,'..')!==false)continue;
  $base=realpath($root['dir']);$path=realpath($root['dir'].DIRECTORY_SEPARATOR.str_replace('/',DIRECTORY_SEPARATOR,$relative));
  if($base&&$path&&strpos($path,$base.DIRECTORY_SEPARATOR)===0&&is_file($path))return $path;
 }
 return null;
}
function lpco50_paths_equal($first,$second){
 $first=rtrim(wp_normalize_path((string)$first),'/');$second=rtrim(wp_normalize_path((string)$second),'/');
 if(DIRECTORY_SEPARATOR==='\\'){$first=strtolower($first);$second=strtolower($second);}
 return $first!==''&&hash_equals($first,$second);
}
function lpco50_legacy_asset_reference($url,$user_id=0){
 $requested_path=lpco50_local_asset_path($url);if(!$requested_path)return null;
 $user_id=$user_id?absint($user_id):get_current_user_id();if(!$user_id)return null;
 $config=lpco4_config();lpco_acl_prime_rules('page',array_keys($config));
 foreach($config as $key=>$unused){
  if($key==='services'||!lpco_acl_can_view_page($key,$user_id))continue;
  $entry=lpco50_public_page($key);if(!$entry)continue;
  $html=lpco50_editor_html($entry['post']->post_content);$cards=lpco50_cards(lpco45_data($key));
  foreach(lpco50_assets($html,$cards) as $asset){
   $candidate_path=lpco50_local_asset_path($asset['url']??'');
   if($candidate_path&&lpco50_paths_equal($candidate_path,$requested_path))return ['page_key'=>$key,'path'=>$requested_path,'asset'=>$asset];
  }
 }
 return null;
}
function lpco50_asset(WP_REST_Request $request){
 $url=(string)$request->get_param('url');$reference=lpco50_legacy_asset_reference($url);
 if(!$reference)return new WP_Error('lpco_asset_not_found','الملف غير متاح.',['status'=>404]);
 $path=$reference['path'];
 $size=filesize($path);if($size===false||$size>20*1024*1024)return new WP_Error('lpco_asset_large','حجم الملف غير مدعوم.',['status'=>413]);
 $bytes=file_get_contents($path);if($bytes===false)return new WP_Error('lpco_asset_read','تعذر قراءة الملف.',['status'=>500]);
 $type=wp_check_filetype($path);$mime=$type['type']?:'application/octet-stream';
 return lpco50_response(['url'=>esc_url_raw($url),'filename'=>sanitize_file_name(basename($path)),'mime'=>$mime,'size'=>(int)$size,'data_base64'=>base64_encode($bytes)]);
}
function lpco51_feedback_image_payload(WP_REST_Request $request){
 $files=$request->get_file_params();
 if(!isset($files['image'])||!is_array($files['image'])||empty($files['image']['name']))return null;
 $file=$files['image'];
 $error=isset($file['error'])?(int)$file['error']:UPLOAD_ERR_NO_FILE;
 if($error===UPLOAD_ERR_NO_FILE)return null;
 if($error!==UPLOAD_ERR_OK)return new WP_Error('lpco_feedback_upload','تعذر رفع الصورة.',['status'=>400]);
 $size=isset($file['size'])?(int)$file['size']:0;
 if($size<=0||$size>5*1024*1024)return new WP_Error('lpco_feedback_image_size','حجم الصورة يجب ألا يتجاوز 5 ميغابايت.',['status'=>413]);
 $tmp=isset($file['tmp_name'])?(string)$file['tmp_name']:'';
 $name=sanitize_file_name((string)$file['name']);
 if($tmp===''||$name==='')return new WP_Error('lpco_feedback_image_invalid','ملف الصورة غير صالح.',['status'=>400]);
 $mimes=['jpg|jpeg'=>'image/jpeg','png'=>'image/png','webp'=>'image/webp'];
 $checked=wp_check_filetype_and_ext($tmp,$name,$mimes);
 $type=(string)($checked['type']??'');
 $ext=(string)($checked['ext']??'');
 if($type===''||$ext===''||!in_array($type,array_values($mimes),true))return new WP_Error('lpco_feedback_image_type','نوع الصورة غير مدعوم. استخدم JPG أو PNG أو WebP.',['status'=>415]);
 $bytes=file_get_contents($tmp);
 if($bytes===false||strlen($bytes)!==$size)return new WP_Error('lpco_feedback_image_read','تعذر قراءة الصورة المرفقة.',['status'=>400]);
 return ['name'=>$name,'type'=>$type,'size'=>$size,'data'=>base64_encode($bytes)];
}
function lpco51_store_feedback_image($post_id,$image){
 if(!is_array($image)||empty($image['data']))return 0;
 update_post_meta($post_id,'lpco_attachment_data',(string)$image['data']);
 update_post_meta($post_id,'lpco_attachment_mime',sanitize_mime_type((string)$image['type']));
 update_post_meta($post_id,'lpco_attachment_name',sanitize_file_name((string)$image['name']));
 update_post_meta($post_id,'lpco_attachment_size',absint($image['size']));
 return 1;
}
function lpco50_submit_feedback(WP_REST_Request $request){
 $input=$request->get_json_params();if(!is_array($input))$input=$request->get_params();
 if(!empty($input['website']))return new WP_Error('lpco_feedback_rejected','تعذر الإرسال.',['status'=>400]);
 $kind=sanitize_key($input['kind']??'');$types=['complaint'=>'شكوى','suggestion'=>'اقتراح','feedback'=>'ملاحظات'];
 if(!isset($types[$kind]))return new WP_Error('lpco_feedback_kind','نوع الطلب غير صالح.',['status'=>400]);
 $fields=[];
 foreach(['name','shop','phone','invoice','details'] as $name){$value=$input[$name]??'';if(!is_string($value))return new WP_Error('lpco_feedback_invalid','بيانات غير صالحة.',['status'=>400]);$fields[$name]=sanitize_textarea_field(wp_unslash($value));$limit=$name==='details'?3000:400;if(strlen($fields[$name])>$limit)return new WP_Error('lpco_feedback_long','البيانات طويلة جداً.',['status'=>400]);}
 if($fields['name']===''||$fields['phone']===''||$fields['details']==='')return new WP_Error('lpco_feedback_required','يرجى استكمال البيانات المطلوبة.',['status'=>400]);
 $image=lpco51_feedback_image_payload($request);if(is_wp_error($image))return $image;
 $rate='lpco50_rate_'.hash_hmac('sha256',$_SERVER['REMOTE_ADDR']??'unknown',wp_salt());
 if(get_transient($rate))return new WP_Error('lpco_feedback_rate','يرجى الانتظار دقيقة قبل إرسال طلب آخر.',['status'=>429]);
 set_transient($rate,1,60);
 $body=$types[$kind]."\nالاسم: ".$fields['name']."\nالمحل: ".$fields['shop']."\nالهاتف: ".$fields['phone']."\nالفاتورة: ".$fields['invoice']."\nالتفاصيل: ".$fields['details'];
 $id=wp_insert_post(['post_type'=>'lpco_feedback','post_status'=>'private','post_title'=>$types[$kind].' – '.wp_generate_password(8,false,false),'post_content'=>$body],true);
 if(is_wp_error($id)||!$id)return new WP_Error('lpco_feedback_save','تعذر حفظ الطلب.',['status'=>500]);
 update_post_meta($id,'lpco_status','new');
 $attachment_saved=0;
 if($image!==null){
  $attachment_saved=lpco51_store_feedback_image($id,$image);
  if(!$attachment_saved){wp_delete_post($id,true);return new WP_Error('lpco_feedback_image_save','تعذر حفظ الصورة المرفقة.',['status'=>500]);}
 }
 return lpco50_response(['success'=>true,'reference'=>(int)$id,'attachment_saved'=>(bool)$attachment_saved,'message'=>'تم استلام طلبك بنجاح.'],201);
}
add_action('rest_api_init',function(){
 register_rest_route('lpco-services/v1','/pages',['methods'=>WP_REST_Server::READABLE,'permission_callback'=>'lpco_acl_rest_authenticate','callback'=>'lpco50_directory']);
 register_rest_route('lpco-services/v1','/pages/(?P<identifier>[a-zA-Z0-9_-]+)',['methods'=>WP_REST_Server::READABLE,'permission_callback'=>'lpco_acl_rest_authenticate','callback'=>'lpco50_page_detail']);
 register_rest_route('lpco-services/v1','/asset',['methods'=>WP_REST_Server::READABLE,'permission_callback'=>'lpco_acl_rest_authenticate','callback'=>'lpco50_asset']);
 register_rest_route('lpco-services/v1','/feedback',['methods'=>WP_REST_Server::CREATABLE,'permission_callback'=>'lpco_acl_rest_authenticate','callback'=>'lpco50_submit_feedback']);
});
