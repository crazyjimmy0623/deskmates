// Everything collectable, plus achievements and activity stations.
// Loaded by the main process (require) and by renderers (<script>, exposes window.Catalog).
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.Catalog = factory();
})(typeof self !== 'undefined' ? self : this, () => {
  // What a character can be doing. Strip mode picks a pose + prop; room mode walks to a matching furniture station.
  const STATIONS = {
    code: { name: '寫程式', icon: '💻', pose: 'type', prop: 'laptop' },
    terminal: { name: '下指令', icon: '⚡', pose: 'command', prop: 'console' },
    read: { name: '閱讀', icon: '📖', pose: 'read', prop: 'book' },
    web: { name: '上網', icon: '🌐', pose: 'read', prop: 'book' },
    write: { name: '寫作', icon: '📜', pose: 'type', prop: 'laptop' },
    art: { name: '畫畫', icon: '🎨', pose: 'paint', prop: 'easel' },
    game: { name: '玩遊戲', icon: '🎮', pose: 'game', prop: null },
    music: { name: '聽音樂', icon: '🎵', pose: 'dance', prop: null },
    chat: { name: '聊天', icon: '💬', pose: 'type', prop: 'laptop' },
    meeting: { name: '開會', icon: '🧑‍🤝‍🧑', pose: 'rest', prop: null },
    wait: { name: '等待', icon: '❗', pose: 'wait', prop: null },
    rest: { name: '休息', icon: '🛋️', pose: 'sleep', prop: null },
    coffee: { name: '喝咖啡', icon: '☕', pose: 'rest', prop: null },
  };

  const RARITY = {
    starter: { name: '初始', color: '#9aa3b5', weight: 0 },
    common: { name: '普通', color: '#7cc47f', weight: 60 },
    rare: { name: '稀有', color: '#5aa7ff', weight: 30 },
    epic: { name: '史詩', color: '#c27bff', weight: 10 },
    legend: { name: '傳說', color: '#ffc83d', weight: 3 },
    // Never pulled and not listed until owned: it arrives through a secret name (secretSkin).
    secret: { name: '秘密', color: '#ffc83d', weight: 0 },
  };

  const ITEMS = [
    // Characters
    { id: 'skin:office', type: 'skin', rarity: 'starter', name: '上班族', desc: '準時打卡，偶爾摸魚' },
    { id: 'skin:scientist', type: 'skin', rarity: 'common', name: '研究員', desc: '把 bug 變成 feature' },
    { id: 'skin:cat', type: 'skin', rarity: 'rare', name: '貓貓', desc: '會踩鍵盤' },
    { id: 'skin:robot', type: 'skin', rarity: 'rare', name: '機器人', desc: '嗶嗶，任務完成' },
    { id: 'skin:droid', type: 'skin', rarity: 'epic', name: '暴走機器人', desc: '不要惹它' },
    { id: 'skin:knight', type: 'skin', rarity: 'secret', name: '小騎士', desc: '數字地下城來的，白盔 T 面罩' },
    { id: 'skin:ninja', type: 'skin', rarity: 'epic', name: '忍者', desc: '悄悄地 commit' },
    { id: 'skin:chef', type: 'skin', rarity: 'epic', name: '廚師', desc: '義大利麵程式碼專家' },
    { id: 'skin:astronaut', type: 'skin', rarity: 'epic', name: '太空人', desc: '在雲端工作' },
    { id: 'skin:commander', type: 'skin', rarity: 'legend', name: '冷酷吉米', desc: '白盔白身、紅披風，話不多' },
    { id: 'skin:mia', type: 'skin', rarity: 'legend', name: '米亞', desc: '《怪物食光》來的，護目鏡不離身' },
    { id: 'skin:bunbun', type: 'skin', rarity: 'legend', name: '邦邦', desc: '《怪物食光》來的，湯勺拿在手上' },
    { id: 'skin:santa', type: 'skin', rarity: 'epic', name: '聖誕老人', desc: '紅外套、白頭髮，禮物送到了' },
    { id: 'skin:tang', type: 'skin', rarity: 'epic', name: '唐裝', desc: '紅底金邊，新年快樂' },
    { id: 'skin:bunny', type: 'skin', rarity: 'epic', name: '兔兔', desc: '耳朵很長，會偷吃紅蘿蔔' },
    { id: 'skin:yukata', type: 'skin', rarity: 'epic', name: '浴衣', desc: '穿去逛夏日祭' },
    { id: 'skin:vampire', type: 'skin', rarity: 'epic', name: '吸血鬼', desc: '臉色蒼白，披風裡是紅色的' },
    { id: 'skin:rockstar', type: 'skin', rarity: 'epic', name: '搖滾巨星', desc: '紅色刺蝟頭配黑皮衣' },
    // Accessories
    { id: 'acc:partyhat', type: 'accessory', rarity: 'common', name: '派對帽' },
    { id: 'acc:flower', type: 'accessory', rarity: 'common', name: '小花' },
    { id: 'acc:glasses', type: 'accessory', rarity: 'common', name: '眼鏡' },
    { id: 'acc:bow', type: 'accessory', rarity: 'common', name: '蝴蝶結' },
    { id: 'acc:headphones', type: 'accessory', rarity: 'rare', name: '耳機' },
    { id: 'acc:sunglasses', type: 'accessory', rarity: 'rare', name: '墨鏡' },
    { id: 'acc:halo', type: 'accessory', rarity: 'rare', name: '光環' },
    { id: 'acc:vr', type: 'accessory', rarity: 'epic', name: 'VR 眼鏡' },
    { id: 'acc:santahat', type: 'accessory', rarity: 'rare', name: '聖誕帽' },
    { id: 'acc:antlers', type: 'accessory', rarity: 'common', name: '麋鹿角' },
    { id: 'acc:tiara', type: 'accessory', rarity: 'rare', name: '新年皇冠' },
    { id: 'acc:starglasses', type: 'accessory', rarity: 'common', name: '星星眼鏡' },
    { id: 'acc:tophat', type: 'accessory', rarity: 'rare', name: '紳士高帽' },
    { id: 'acc:elfhat', type: 'accessory', rarity: 'common', name: '小精靈帽' },
    { id: 'acc:earmuffs', type: 'accessory', rarity: 'common', name: '耳罩' },
    { id: 'acc:lionhead', type: 'accessory', rarity: 'epic', name: '舞獅頭' },
    { id: 'acc:wealthhat', type: 'accessory', rarity: 'rare', name: '財神帽' },
    { id: 'acc:buns', type: 'accessory', rarity: 'common', name: '包包頭' },
    { id: 'acc:hearts', type: 'accessory', rarity: 'common', name: '愛心頭飾' },
    { id: 'acc:cupidwings', type: 'accessory', rarity: 'epic', name: '天使翅膀' },
    { id: 'acc:heartglasses', type: 'accessory', rarity: 'common', name: '愛心眼鏡' },
    { id: 'acc:flowercrown', type: 'accessory', rarity: 'rare', name: '花冠' },
    { id: 'acc:bunnyears', type: 'accessory', rarity: 'rare', name: '兔耳' },
    { id: 'acc:eggshell', type: 'accessory', rarity: 'rare', name: '蛋殼帽' },
    { id: 'acc:bonnet', type: 'accessory', rarity: 'common', name: '春日草帽' },
    { id: 'acc:dragonhorns', type: 'accessory', rarity: 'rare', name: '龍角' },
    { id: 'acc:racerband', type: 'accessory', rarity: 'common', name: '划槳頭巾' },
    { id: 'acc:strawhat', type: 'accessory', rarity: 'rare', name: '斗笠' },
    { id: 'acc:foxmask', type: 'accessory', rarity: 'rare', name: '狐狸面具' },
    { id: 'acc:sunhat', type: 'accessory', rarity: 'common', name: '遮陽草帽' },
    { id: 'acc:snorkel', type: 'accessory', rarity: 'rare', name: '潛水鏡' },
    { id: 'acc:pomelohat', type: 'accessory', rarity: 'common', name: '柚子帽' },
    { id: 'acc:moonhairpin', type: 'accessory', rarity: 'common', name: '月亮髮簪' },
    { id: 'acc:witchhat', type: 'accessory', rarity: 'rare', name: '巫婆帽' },
    { id: 'acc:pumpkinhead', type: 'accessory', rarity: 'epic', name: '南瓜帽' },
    { id: 'acc:devilhorns', type: 'accessory', rarity: 'common', name: '惡魔角' },
    { id: 'acc:foxtail', type: 'accessory', rarity: 'rare', name: '狐狸尾巴' },
    { id: 'acc:dinotail', type: 'accessory', rarity: 'common', name: '恐龍尾巴' },
    { id: 'acc:deviltail', type: 'accessory', rarity: 'common', name: '惡魔尾巴' },
    { id: 'acc:batwings', type: 'accessory', rarity: 'rare', name: '蝙蝠翅膀' },
    { id: 'acc:jetpack', type: 'accessory', rarity: 'epic', name: '噴射背包', desc: '隨時準備起飛' },
    { id: 'acc:thong', type: 'accessory', rarity: 'epic', name: '丁字褲', desc: '穿在褲子外面，很有自信' },
    { id: 'acc:tutu', type: 'accessory', rarity: 'rare', name: '芭蕾舞裙' },
    { id: 'acc:hulaskirt', type: 'accessory', rarity: 'common', name: '草裙' },
    { id: 'acc:duckfloat', type: 'accessory', rarity: 'rare', name: '小鴨泳圈', desc: '上班也要套著' },
    { id: 'acc:superbriefs', type: 'accessory', rarity: 'common', name: '內褲外穿' },
    { id: 'acc:bowtie', type: 'accessory', rarity: 'common', name: '領結' },
    { id: 'acc:goldchain', type: 'accessory', rarity: 'rare', name: '大金鍊' },
    { id: 'acc:scarf', type: 'accessory', rarity: 'common', name: '條紋圍巾' },
    { id: 'acc:lei', type: 'accessory', rarity: 'common', name: '花環' },
    { id: 'acc:mustache', type: 'accessory', rarity: 'common', name: '八字鬍' },
    { id: 'acc:clownnose', type: 'accessory', rarity: 'common', name: '小丑鼻' },
    // Floors
    { id: 'floor:cyber', type: 'floor', rarity: 'starter', name: '金屬網格' },
    { id: 'floor:neon', type: 'floor', rarity: 'common', name: '霓虹地磚' },
    { id: 'floor:wood', type: 'floor', rarity: 'starter', name: '木地板' },
    { id: 'floor:tile', type: 'floor', rarity: 'starter', name: '磁磚' },
    { id: 'floor:carpet', type: 'floor', rarity: 'common', name: '地毯' },
    { id: 'floor:stone', type: 'floor', rarity: 'common', name: '石磚' },
    { id: 'floor:marble', type: 'floor', rarity: 'rare', name: '大理石' },
    { id: 'floor:terra', type: 'floor', rarity: 'starter', name: '紅陶磚' },
    { id: 'floor:plank', type: 'floor', rarity: 'starter', name: '木棧板' },
    { id: 'floor:sand', type: 'floor', rarity: 'starter', name: '沙灘' },
    { id: 'floor:magic', type: 'floor', rarity: 'rare', name: '星星地毯' },
    { id: 'floor:grass', type: 'floor', rarity: 'rare', name: '草地' },
    // Walls
    { id: 'wall:plum', type: 'wall', rarity: 'starter', name: '酒紅牆' },
    { id: 'wall:cyber', type: 'wall', rarity: 'starter', name: '霓虹金屬牆' },
    { id: 'wall:cream', type: 'wall', rarity: 'starter', name: '米色牆' },
    { id: 'wall:brick', type: 'wall', rarity: 'common', name: '紅磚牆' },
    { id: 'wall:navy', type: 'wall', rarity: 'common', name: '深藍牆' },
    { id: 'wall:mint', type: 'wall', rarity: 'rare', name: '薄荷牆' },
    { id: 'wall:wood', type: 'wall', rarity: 'starter', name: '木板牆' },
    { id: 'wall:bamboo', type: 'wall', rarity: 'starter', name: '竹牆' },
    { id: 'wall:log', type: 'wall', rarity: 'starter', name: '圓木牆' },
    { id: 'wall:stone', type: 'wall', rarity: 'common', name: '石牆' },
    { id: 'wall:glass', type: 'wall', rarity: 'rare', name: '玻璃溫室' },
    // Furniture
    { id: 'obj:desk', type: 'furniture', rarity: 'starter', name: '電腦桌' },
    { id: 'obj:server', type: 'furniture', rarity: 'starter', name: '伺服器' },
    { id: 'obj:bookshelf', type: 'furniture', rarity: 'starter', name: '書櫃' },
    { id: 'obj:globe', type: 'furniture', rarity: 'starter', name: '地球儀' },
    { id: 'obj:table', type: 'furniture', rarity: 'starter', name: '會議桌' },
    { id: 'obj:bell', type: 'furniture', rarity: 'starter', name: '櫃台鈴' },
    { id: 'obj:sofa', type: 'furniture', rarity: 'starter', name: '沙發' },
    { id: 'obj:coffee', type: 'furniture', rarity: 'starter', name: '咖啡機' },
    { id: 'obj:plant', type: 'furniture', rarity: 'starter', name: '盆栽' },
    { id: 'obj:bed', type: 'furniture', rarity: 'starter', name: '床' },
    { id: 'obj:boxes', type: 'furniture', rarity: 'starter', name: '紙箱' },
    { id: 'obj:shelf', type: 'furniture', rarity: 'starter', name: '壁架' },
    { id: 'obj:window', type: 'furniture', rarity: 'starter', name: '窗戶' },
    { id: 'obj:fridge', type: 'furniture', rarity: 'starter', name: '發光冰櫃' },
    { id: 'obj:shopdoor', type: 'furniture', rarity: 'starter', name: '店門' },
    { id: 'obj:sign', type: 'furniture', rarity: 'starter', name: '招牌' },
    { id: 'obj:bin', type: 'furniture', rarity: 'starter', name: '垃圾桶' },
    { id: 'obj:streetlamp', type: 'furniture', rarity: 'starter', name: '路燈' },
    { id: 'obj:aircon', type: 'furniture', rarity: 'starter', name: '冷氣室外機' },
    { id: 'obj:telescope', type: 'furniture', rarity: 'common', name: '望遠鏡' },
    { id: 'obj:tree', type: 'plant', rarity: 'starter', name: '樹' },
    { id: 'obj:bush', type: 'plant', rarity: 'starter', name: '灌木' },
    { id: 'obj:lilypad', type: 'furniture', rarity: 'starter', name: '荷葉' },
    { id: 'obj:boat', type: 'furniture', rarity: 'common', name: '小船' },
    { id: 'obj:planter', type: 'furniture', rarity: 'starter', name: '花台' },
    { id: 'obj:cauldron', type: 'furniture', rarity: 'rare', name: '魔藥鍋' },
    { id: 'obj:potions', type: 'furniture', rarity: 'common', name: '藥水架' },
    { id: 'obj:crate', type: 'furniture', rarity: 'starter', name: '木箱' },
    { id: 'obj:barrel', type: 'furniture', rarity: 'starter', name: '木桶' },
    { id: 'obj:chair', type: 'furniture', rarity: 'starter', name: '椅子' },
    { id: 'obj:stool', type: 'furniture', rarity: 'starter', name: '吧台椅' },
    { id: 'obj:books', type: 'furniture', rarity: 'starter', name: '書堆' },
    { id: 'obj:signboard', type: 'furniture', rarity: 'common', name: '立牌' },
    { id: 'obj:watertank', type: 'furniture', rarity: 'common', name: '水塔' },
    { id: 'obj:antenna', type: 'furniture', rarity: 'common', name: '天線' },
    { id: 'obj:walllamp', type: 'furniture', rarity: 'starter', name: '壁燈' },
    { id: 'obj:palm', type: 'plant', rarity: 'starter', name: '椰子樹' },
    { id: 'obj:umbrella', type: 'furniture', rarity: 'starter', name: '海灘陽傘' },
    { id: 'obj:lounger', type: 'furniture', rarity: 'starter', name: '躺椅' },
    { id: 'obj:surfboard', type: 'furniture', rarity: 'common', name: '衝浪板' },
    { id: 'obj:tiki', type: 'furniture', rarity: 'starter', name: '火把' },
    { id: 'obj:campfire', type: 'furniture', rarity: 'starter', name: '營火' },
    { id: 'obj:logpile', type: 'furniture', rarity: 'starter', name: '柴堆' },
    { id: 'obj:mushroom', type: 'plant', rarity: 'starter', name: '蘑菇' },
    { id: 'obj:lantern', type: 'furniture', rarity: 'starter', name: '提燈' },
    { id: 'obj:waterfall', type: 'furniture', rarity: 'common', name: '瀑布' },
    { id: 'obj:hangplant', type: 'furniture', rarity: 'starter', name: '吊盆' },
    { id: 'obj:meter', type: 'furniture', rarity: 'starter', name: '電錶箱' },
    { id: 'obj:ivy', type: 'furniture', rarity: 'common', name: '爬藤' },
    { id: 'obj:windowbox', type: 'furniture', rarity: 'common', name: '窗台花箱' },
    { id: 'obj:banner', type: 'furniture', rarity: 'common', name: '掛旗' },
    { id: 'obj:easel', type: 'furniture', rarity: 'common', name: '畫架' },
    { id: 'obj:rug', type: 'furniture', rarity: 'common', name: '小地毯' },
    { id: 'obj:lamp', type: 'furniture', rarity: 'common', name: '立燈' },
    { id: 'obj:clock', type: 'furniture', rarity: 'common', name: '時鐘' },
    { id: 'obj:poster', type: 'furniture', rarity: 'common', name: '海報' },
    { id: 'obj:whiteboard', type: 'furniture', rarity: 'common', name: '白板' },
    { id: 'obj:vending', type: 'furniture', rarity: 'common', name: '販賣機' },
    { id: 'obj:catbed', type: 'furniture', rarity: 'common', name: '貓窩' },
    { id: 'obj:arcade', type: 'furniture', rarity: 'rare', name: '街機' },
    { id: 'obj:piano', type: 'furniture', rarity: 'rare', name: '鋼琴' },
    { id: 'obj:tv', type: 'furniture', rarity: 'rare', name: '電視遊樂器' },
    { id: 'obj:aquarium', type: 'furniture', rarity: 'rare', name: '水族箱' },
    { id: 'obj:trophy', type: 'furniture', rarity: 'rare', name: '獎盃櫃' },
    { id: 'obj:fireplace', type: 'furniture', rarity: 'epic', name: '壁爐' },
    // Home comforts
    { id: 'obj:armchair', type: 'furniture', rarity: 'starter', name: '單人沙發' },
    { id: 'obj:nightstand', type: 'furniture', rarity: 'starter', name: '床頭櫃' },
    { id: 'obj:waterdispenser', type: 'furniture', rarity: 'starter', name: '飲水機' },
    { id: 'obj:beanbag', type: 'furniture', rarity: 'common', name: '懶骨頭' },
    { id: 'obj:fan', type: 'furniture', rarity: 'common', name: '電風扇' },
    { id: 'obj:candles', type: 'furniture', rarity: 'common', name: '蠟燭' },
    { id: 'obj:plush', type: 'furniture', rarity: 'common', name: '熊熊玩偶' },
    { id: 'obj:kitchen', type: 'furniture', rarity: 'common', name: '流理台', desc: '居民會來泡茶' },
    { id: 'obj:lavalamp', type: 'furniture', rarity: 'rare', name: '熔岩燈' },
    // More for the walls
    { id: 'obj:calendar', type: 'furniture', rarity: 'starter', name: '月曆' },
    { id: 'obj:corkboard', type: 'furniture', rarity: 'starter', name: '軟木公告板' },
    { id: 'obj:painting', type: 'furniture', rarity: 'common', name: '風景畫' },
    { id: 'obj:photowall', type: 'furniture', rarity: 'common', name: '照片牆' },
    { id: 'obj:dartboard', type: 'furniture', rarity: 'common', name: '飛鏢靶' },
    { id: 'obj:stringlights', type: 'furniture', rarity: 'rare', name: '串燈', desc: '晚上會一閃一閃' },
    // Garden and yard
    { id: 'obj:bench', type: 'furniture', rarity: 'starter', name: '公園長椅' },
    { id: 'obj:mailbox', type: 'furniture', rarity: 'starter', name: '信箱' },
    { id: 'obj:fence', type: 'furniture', rarity: 'starter', name: '白色柵欄' },
    { id: 'obj:gnome', type: 'furniture', rarity: 'common', name: '花園小矮人' },
    { id: 'obj:birdhouse', type: 'furniture', rarity: 'common', name: '鳥屋', desc: '偶爾會有小鳥來' },
    { id: 'obj:well', type: 'furniture', rarity: 'rare', name: '水井' },
    { id: 'obj:swing', type: 'furniture', rarity: 'rare', name: '鞦韆' },
    { id: 'obj:snowman', type: 'furniture', rarity: 'rare', name: '雪人' },
    { id: 'obj:fountain', type: 'furniture', rarity: 'epic', name: '噴水池' },
    { id: 'obj:hedge', type: 'plant', rarity: 'starter', name: '樹籬' },
    { id: 'obj:flowerbed', type: 'plant', rarity: 'common', name: '花圃' },
    { id: 'obj:sunflower', type: 'plant', rarity: 'common', name: '向日葵' },
    { id: 'obj:cactus', type: 'plant', rarity: 'common', name: '仙人掌' },
    { id: 'obj:pumpkin', type: 'plant', rarity: 'rare', name: '南瓜', desc: '天黑會變成南瓜燈' },
    { id: 'obj:wardrobe', type: 'furniture', rarity: 'common', name: '衣櫃' },
    { id: 'obj:dresser', type: 'furniture', rarity: 'common', name: '五斗櫃' },
    { id: 'obj:guitar', type: 'furniture', rarity: 'common', name: '吉他', desc: '居民會來彈兩下' },
    { id: 'obj:turntable', type: 'furniture', rarity: 'rare', name: '黑膠唱機', desc: '聽音樂的好地方' },
    { id: 'obj:writingdesk', type: 'furniture', rarity: 'rare', name: '打字機書桌', desc: 'AI 寫文件、居民寫日記都來這裡' },
    { id: 'obj:kotatsu', type: 'furniture', rarity: 'rare', name: '暖桌', desc: '大家圍著聊天，還有橘子' },
    { id: 'obj:neon', type: 'furniture', rarity: 'epic', name: '霓虹燈' },
    // Plants: trees and greenery to plant on the lawn
    { id: 'obj:pine', type: 'plant', rarity: 'starter', name: '松樹' },
    { id: 'obj:rock', type: 'plant', rarity: 'starter', name: '岩石' },
    { id: 'obj:birch', type: 'plant', rarity: 'common', name: '白樺' },
    { id: 'obj:bamboo', type: 'plant', rarity: 'common', name: '竹子' },
    { id: 'obj:jungle', type: 'plant', rarity: 'common', name: '熱帶灌木' },
    { id: 'obj:maple', type: 'plant', rarity: 'rare', name: '楓樹' },
    { id: 'obj:sakura', type: 'plant', rarity: 'rare', name: '櫻花樹' },
    // Christmas
    { id: 'obj:xmastree', type: 'furniture', rarity: 'rare', name: '聖誕樹', desc: '晚上燈會亮，頂上有星星' },
    { id: 'obj:gifts', type: 'furniture', rarity: 'common', name: '禮物堆' },
    { id: 'obj:stockings', type: 'furniture', rarity: 'common', name: '聖誕襪', desc: '掛在壁爐上面剛好' },
    { id: 'obj:wreath', type: 'furniture', rarity: 'common', name: '聖誕花圈' },
    { id: 'obj:candycane', type: 'furniture', rarity: 'common', name: '拐杖糖' },
    { id: 'obj:gingerbread', type: 'furniture', rarity: 'rare', name: '薑餅屋', desc: '天黑窗戶會亮燈' },
    // 新年
    { id: 'obj:balloons', type: 'furniture', rarity: 'common', name: '氣球束' },
    { id: 'obj:champagne', type: 'furniture', rarity: 'rare', name: '香檳塔' },
    { id: 'obj:sparklers', type: 'furniture', rarity: 'common', name: '仙女棒', desc: '天黑後閃得更亮' },
    { id: 'obj:countdown', type: 'furniture', rarity: 'rare', name: '倒數大鐘', desc: '差一分鐘就十二點' },
    { id: 'obj:discoball', type: 'furniture', rarity: 'epic', name: '迷幻球', desc: '天黑後滿地都是光點' },
    { id: 'obj:confetti', type: 'furniture', rarity: 'common', name: '彩紙拉炮' },
    { id: 'obj:nybanner', type: 'furniture', rarity: 'common', name: '派對布條' },
    { id: 'obj:djbooth', type: 'furniture', rarity: 'rare', name: 'DJ 台' },
    { id: 'obj:snacks', type: 'furniture', rarity: 'common', name: '派對點心' },
    { id: 'obj:photobooth', type: 'furniture', rarity: 'rare', name: '拍照框' },
    { id: 'obj:starballoons', type: 'furniture', rarity: 'rare', name: '星星氣球' },
    { id: 'obj:carpet', type: 'furniture', rarity: 'common', name: '紅地毯' },
    { id: 'obj:velvetrope', type: 'furniture', rarity: 'common', name: '紅龍柱' },
    { id: 'obj:cake', type: 'furniture', rarity: 'rare', name: '派對蛋糕' },
    { id: 'obj:glowsticks', type: 'furniture', rarity: 'common', name: '螢光棒', desc: '天黑會發光' },
    // 聖誕節
    { id: 'obj:sleigh', type: 'furniture', rarity: 'epic', name: '雪橇', desc: '後面載了一袋禮物' },
    { id: 'obj:nutcracker', type: 'furniture', rarity: 'rare', name: '胡桃鉗士兵' },
    { id: 'obj:snowglobe', type: 'furniture', rarity: 'rare', name: '雪花水晶球', desc: '裡面一直在下雪' },
    { id: 'obj:xmaslights', type: 'furniture', rarity: 'common', name: '聖誕燈串', desc: '天黑後一閃一閃' },
    { id: 'obj:poinsettia', type: 'plant', rarity: 'common', name: '聖誕紅' },
    { id: 'obj:cookies', type: 'furniture', rarity: 'common', name: '牛奶餅乾', desc: '留給聖誕老人的' },
    { id: 'obj:mistletoe', type: 'furniture', rarity: 'common', name: '槲寄生' },
    { id: 'obj:reindeer', type: 'furniture', rarity: 'epic', name: '發光麋鹿', desc: '天黑後整隻亮起來' },
    { id: 'obj:bells', type: 'furniture', rarity: 'common', name: '聖誕鈴鐺' },
    { id: 'obj:advent', type: 'furniture', rarity: 'common', name: '降臨曆' },
    // 春節
    { id: 'obj:lanterns', type: 'furniture', rarity: 'rare', name: '紅燈籠', desc: '天黑後亮起來' },
    { id: 'obj:couplets', type: 'furniture', rarity: 'common', name: '春聯' },
    { id: 'obj:fu', type: 'furniture', rarity: 'common', name: '福字' },
    { id: 'obj:firecrackers', type: 'furniture', rarity: 'common', name: '鞭炮串' },
    { id: 'obj:kumquat', type: 'plant', rarity: 'common', name: '金桔盆栽', desc: '掛了兩個紅包' },
    { id: 'obj:plumblossom', type: 'plant', rarity: 'rare', name: '梅花盆景' },
    { id: 'obj:narcissus', type: 'plant', rarity: 'common', name: '水仙花' },
    { id: 'obj:candybox', type: 'furniture', rarity: 'common', name: '糖果盒' },
    { id: 'obj:redpackets', type: 'furniture', rarity: 'common', name: '紅包' },
    { id: 'obj:liondance', type: 'furniture', rarity: 'epic', name: '舞獅', desc: '會眨眼' },
    { id: 'obj:palacelantern', type: 'furniture', rarity: 'rare', name: '宮燈', desc: '天黑後亮起來' },
    { id: 'obj:goldingots', type: 'furniture', rarity: 'rare', name: '金元寶' },
    { id: 'obj:mahjong', type: 'furniture', rarity: 'epic', name: '麻將桌' },
    { id: 'obj:hotpot', type: 'furniture', rarity: 'rare', name: '圍爐火鍋', desc: '一直冒著熱氣' },
    { id: 'obj:gong', type: 'furniture', rarity: 'common', name: '銅鑼' },
    { id: 'obj:tea', type: 'furniture', rarity: 'common', name: '茶具' },
    { id: 'obj:mandarins', type: 'furniture', rarity: 'common', name: '橘子盤' },
    // 情人節
    { id: 'obj:heartballoons', type: 'furniture', rarity: 'common', name: '愛心氣球' },
    { id: 'obj:roses', type: 'furniture', rarity: 'common', name: '玫瑰花瓶' },
    { id: 'obj:chocolates', type: 'furniture', rarity: 'rare', name: '愛心巧克力' },
    { id: 'obj:rosearch', type: 'furniture', rarity: 'rare', name: '玫瑰拱門' },
    { id: 'obj:loveseat', type: 'furniture', rarity: 'rare', name: '愛心雙人椅' },
    { id: 'obj:candledinner', type: 'furniture', rarity: 'epic', name: '燭光晚餐', desc: '燭火會閃，天黑更亮' },
    { id: 'obj:teddy', type: 'furniture', rarity: 'common', name: '泰迪熊' },
    { id: 'obj:heartgarland', type: 'furniture', rarity: 'common', name: '愛心吊飾' },
    { id: 'obj:cupid', type: 'furniture', rarity: 'epic', name: '邱比特雕像' },
    { id: 'obj:heartneon', type: 'furniture', rarity: 'rare', name: '愛心霓虹', desc: '天黑後亮粉紅色' },
    { id: 'obj:rosepetals', type: 'furniture', rarity: 'common', name: '玫瑰花瓣' },
    { id: 'obj:macarons', type: 'furniture', rarity: 'common', name: '馬卡龍塔' },
    { id: 'obj:lovelock', type: 'furniture', rarity: 'common', name: '愛情鎖' },
    { id: 'obj:musicbox', type: 'furniture', rarity: 'rare', name: '音樂盒', desc: '小人偶會轉圈' },
    { id: 'obj:tulips', type: 'plant', rarity: 'common', name: '鬱金香' },
    { id: 'obj:lovebirds', type: 'furniture', rarity: 'rare', name: '愛情鳥', desc: '偶爾會靠在一起' },
    // 復活節
    { id: 'obj:eggbasket', type: 'furniture', rarity: 'common', name: '彩蛋籃' },
    { id: 'obj:chicks', type: 'furniture', rarity: 'common', name: '小雞', desc: '會低頭啄地' },
    { id: 'obj:picnic', type: 'furniture', rarity: 'common', name: '野餐墊' },
    { id: 'obj:bigegg', type: 'furniture', rarity: 'rare', name: '巨大彩蛋' },
    { id: 'obj:bunnystatue', type: 'furniture', rarity: 'rare', name: '兔子石像' },
    { id: 'obj:eggtree', type: 'plant', rarity: 'rare', name: '彩蛋樹' },
    { id: 'obj:hyacinth', type: 'plant', rarity: 'common', name: '風信子' },
    { id: 'obj:carrots', type: 'furniture', rarity: 'common', name: '紅蘿蔔田' },
    { id: 'obj:eggcart', type: 'furniture', rarity: 'rare', name: '彩蛋推車' },
    { id: 'obj:nest', type: 'furniture', rarity: 'common', name: '鳥巢' },
    { id: 'obj:paintkit', type: 'furniture', rarity: 'common', name: '彩蛋顏料' },
    { id: 'obj:burrow', type: 'furniture', rarity: 'common', name: '兔子洞', desc: '兔子偶爾探出頭' },
    { id: 'obj:springwreath', type: 'furniture', rarity: 'common', name: '春日花圈' },
    { id: 'obj:buntings', type: 'furniture', rarity: 'common', name: '三角旗' },
    { id: 'obj:lamb', type: 'furniture', rarity: 'rare', name: '小羊' },
    { id: 'obj:carrotcake', type: 'furniture', rarity: 'common', name: '紅蘿蔔蛋糕' },
    { id: 'obj:birdbath', type: 'furniture', rarity: 'common', name: '鳥浴盆', desc: '小鳥會來玩水' },
    // 端午節
    { id: 'obj:dragonboat', type: 'furniture', rarity: 'epic', name: '龍舟', desc: '要放在水上' },
    { id: 'obj:zongzi', type: 'furniture', rarity: 'common', name: '粽子' },
    { id: 'obj:sachets', type: 'furniture', rarity: 'common', name: '香包' },
    { id: 'obj:mugwort', type: 'furniture', rarity: 'common', name: '艾草' },
    { id: 'obj:boatdrum', type: 'furniture', rarity: 'rare', name: '龍舟鼓' },
    { id: 'obj:realgar', type: 'furniture', rarity: 'common', name: '雄黃酒' },
    { id: 'obj:eggstand', type: 'furniture', rarity: 'common', name: '立蛋', desc: '正午才立得起來' },
    { id: 'obj:zongzipot', type: 'furniture', rarity: 'rare', name: '煮粽鍋', desc: '一直冒著熱氣' },
    { id: 'obj:dragonhead', type: 'furniture', rarity: 'rare', name: '龍頭柱' },
    { id: 'obj:paddles', type: 'furniture', rarity: 'common', name: '船槳架' },
    { id: 'obj:raceflag', type: 'furniture', rarity: 'common', name: '隊旗' },
    { id: 'obj:calamus', type: 'plant', rarity: 'common', name: '菖蒲' },
    { id: 'obj:threads', type: 'furniture', rarity: 'common', name: '五彩線' },
    { id: 'obj:pavilion', type: 'furniture', rarity: 'epic', name: '涼亭' },
    { id: 'obj:lotus', type: 'furniture', rarity: 'common', name: '荷花' },
    { id: 'obj:paperfan', type: 'furniture', rarity: 'common', name: '團扇' },
    { id: 'obj:koi', type: 'furniture', rarity: 'rare', name: '錦鯉', desc: '在水裡繞圈游' },
    // 夏日祭
    { id: 'obj:goldfish', type: 'furniture', rarity: 'rare', name: '撈金魚', desc: '金魚會游來游去' },
    { id: 'obj:windchime', type: 'furniture', rarity: 'common', name: '風鈴', desc: '隨風輕輕擺動' },
    { id: 'obj:watermelon', type: 'furniture', rarity: 'common', name: '西瓜' },
    { id: 'obj:floatring', type: 'furniture', rarity: 'common', name: '游泳圈', desc: '要放在水上' },
    { id: 'obj:yatai', type: 'furniture', rarity: 'epic', name: '祭典攤位', desc: '天黑後燈籠會亮' },
    { id: 'obj:paperlanterns', type: 'furniture', rarity: 'common', name: '祭典燈籠', desc: '天黑後亮起來' },
    { id: 'obj:shavedice', type: 'furniture', rarity: 'common', name: '刨冰' },
    { id: 'obj:yoyoballoons', type: 'furniture', rarity: 'common', name: '水球' },
    { id: 'obj:taikodrum', type: 'furniture', rarity: 'rare', name: '太鼓' },
    { id: 'obj:ringtoss', type: 'furniture', rarity: 'common', name: '套圈圈' },
    { id: 'obj:cottoncandy', type: 'furniture', rarity: 'common', name: '棉花糖' },
    { id: 'obj:uchiwa', type: 'furniture', rarity: 'common', name: '金魚團扇' },
    { id: 'obj:katori', type: 'furniture', rarity: 'common', name: '蚊香豬', desc: '一直冒著細細的煙' },
    { id: 'obj:pool', type: 'furniture', rarity: 'rare', name: '充氣泳池' },
    { id: 'obj:morningglory', type: 'plant', rarity: 'common', name: '牽牛花' },
    { id: 'obj:ramune', type: 'furniture', rarity: 'common', name: '彈珠汽水' },
    // 中秋節
    { id: 'obj:mooncakes', type: 'furniture', rarity: 'common', name: '月餅' },
    { id: 'obj:pomelos', type: 'furniture', rarity: 'common', name: '柚子' },
    { id: 'obj:rabbitlantern', type: 'furniture', rarity: 'rare', name: '兔子燈', desc: '天黑後亮起來' },
    { id: 'obj:bbqgrill', type: 'furniture', rarity: 'rare', name: '中秋烤肉', desc: '炭火一直冒煙' },
    { id: 'obj:moonrabbit', type: 'furniture', rarity: 'rare', name: '玉兔搗藥', desc: '一直在搗藥' },
    { id: 'obj:osmanthus', type: 'plant', rarity: 'common', name: '桂花樹' },
    { id: 'obj:moongate', type: 'furniture', rarity: 'epic', name: '月洞門' },
    { id: 'obj:moonviewing', type: 'furniture', rarity: 'rare', name: '賞月桌' },
    { id: 'obj:lanternpole', type: 'furniture', rarity: 'common', name: '燈籠竿', desc: '天黑後亮起來' },
    { id: 'obj:starfruitlantern', type: 'furniture', rarity: 'common', name: '楊桃燈', desc: '天黑後亮起來' },
    { id: 'obj:riverlanterns', type: 'furniture', rarity: 'common', name: '水燈', desc: '放在水上，天黑會亮' },
    { id: 'obj:cloudscreen', type: 'furniture', rarity: 'rare', name: '雲月屏風' },
    { id: 'obj:grillskewers', type: 'furniture', rarity: 'common', name: '烤肉串' },
    { id: 'obj:riddles', type: 'furniture', rarity: 'common', name: '燈謎' },
    { id: 'obj:mooncakebox', type: 'furniture', rarity: 'rare', name: '月餅禮盒' },
    { id: 'obj:skylantern', type: 'furniture', rarity: 'rare', name: '天燈', desc: '飄上飄下，天黑會亮' },
    { id: 'obj:moonlamp', type: 'furniture', rarity: 'common', name: '月亮燈', desc: '天黑後亮起來' },
    // 萬聖節
    { id: 'obj:gravestone', type: 'furniture', rarity: 'common', name: '墓碑' },
    { id: 'obj:cobweb', type: 'furniture', rarity: 'common', name: '蜘蛛網', desc: '小蜘蛛會垂下來' },
    { id: 'obj:ghost', type: 'furniture', rarity: 'rare', name: '小幽靈', desc: '在空中飄' },
    { id: 'obj:candybowl', type: 'furniture', rarity: 'common', name: '糖果鍋' },
    { id: 'obj:jackolanterns', type: 'furniture', rarity: 'rare', name: '南瓜燈', desc: '天黑後臉會亮' },
    { id: 'obj:skeleton', type: 'furniture', rarity: 'rare', name: '骷髏' },
    { id: 'obj:coffin', type: 'furniture', rarity: 'rare', name: '棺材' },
    { id: 'obj:scarecrow', type: 'furniture', rarity: 'common', name: '稻草人' },
    { id: 'obj:hauntedtree', type: 'furniture', rarity: 'rare', name: '鬼樹', desc: '掛著一盞小燈籠' },
    { id: 'obj:skullcandles', type: 'furniture', rarity: 'common', name: '骷髏蠟燭', desc: '燭火會閃' },
    { id: 'obj:broom', type: 'furniture', rarity: 'common', name: '魔女掃帚' },
    { id: 'obj:blackcat', type: 'furniture', rarity: 'common', name: '黑貓', desc: '會眨眼' },
    { id: 'obj:crystalball', type: 'furniture', rarity: 'rare', name: '水晶球', desc: '裡面霧氣在轉' },
    { id: 'obj:batgarland', type: 'furniture', rarity: 'common', name: '蝙蝠吊飾' },
    // Lv11 咖啡廳 (the café)
    { id: 'obj:espressobar', type: 'furniture', rarity: 'rare', name: '咖啡吧台', desc: '有人煮咖啡時會冒蒸氣' },
    { id: 'obj:grinder', type: 'furniture', rarity: 'common', name: '磨豆機小櫃' },
    { id: 'obj:menuboard', type: 'furniture', rarity: 'common', name: '黑板菜單' },
    { id: 'obj:pastrycase', type: 'furniture', rarity: 'rare', name: '甜點櫃', desc: '晚上櫃子裡會亮燈' },
    { id: 'obj:cafetable', type: 'furniture', rarity: 'common', name: '咖啡座' },
    { id: 'obj:beansacks', type: 'furniture', rarity: 'common', name: '咖啡豆麻袋' },
    { id: 'obj:mugshelf', type: 'furniture', rarity: 'common', name: '馬克杯架' },
    { id: 'obj:cafesign', type: 'furniture', rarity: 'common', name: '立式黑板' },
    { id: 'obj:pourover', type: 'furniture', rarity: 'rare', name: '手沖咖啡台' },
    { id: 'floor:checker', type: 'floor', rarity: 'rare', name: '黑白格地磚' },
    // Lv12 溫室花園 (the greenhouse)
    { id: 'obj:plantwall', type: 'furniture', rarity: 'rare', name: '盆栽牆' },
    { id: 'obj:wateringcan', type: 'furniture', rarity: 'common', name: '澆水壺' },
    { id: 'obj:pottingbench', type: 'furniture', rarity: 'rare', name: '園藝工作台' },
    { id: 'obj:monstera', type: 'furniture', rarity: 'common', name: '龜背芋' },
    { id: 'obj:orchids', type: 'furniture', rarity: 'common', name: '蝴蝶蘭' },
    { id: 'obj:seedlings', type: 'furniture', rarity: 'common', name: '育苗盤' },
    { id: 'obj:terrarium', type: 'furniture', rarity: 'rare', name: '玻璃生態瓶' },
    { id: 'obj:tomatoes', type: 'furniture', rarity: 'common', name: '番茄架' },
    { id: 'obj:flowercart', type: 'furniture', rarity: 'rare', name: '花車' },
    { id: 'obj:fernstand', type: 'furniture', rarity: 'common', name: '蕨類花架' },
    { id: 'obj:succulents', type: 'furniture', rarity: 'common', name: '多肉組合' },
    { id: 'obj:lemontree', type: 'furniture', rarity: 'rare', name: '檸檬樹盆栽' },
    { id: 'obj:birdofparadise', type: 'furniture', rarity: 'rare', name: '天堂鳥' },
    { id: 'obj:herbbox', type: 'furniture', rarity: 'common', name: '香草箱' },
    { id: 'wall:trellis', type: 'wall', rarity: 'rare', name: '爬藤格柵牆' },
    // Lv13 和風 (Japanese room)
    { id: 'obj:chabudai', type: 'furniture', rarity: 'common', name: '矮桌與坐墊' },
    { id: 'obj:bonsai', type: 'furniture', rarity: 'rare', name: '松樹盆景' },
    { id: 'obj:andon', type: 'furniture', rarity: 'common', name: '行燈', desc: '晚上紙罩會亮' },
    { id: 'obj:kakejiku', type: 'furniture', rarity: 'common', name: '山水掛軸' },
    { id: 'obj:toro', type: 'furniture', rarity: 'rare', name: '石燈籠', desc: '晚上窗裡點著燈' },
    { id: 'obj:tsukubai', type: 'furniture', rarity: 'rare', name: '竹筒洗手缽', desc: '竹筒一直滴水' },
    { id: 'obj:noren', type: 'furniture', rarity: 'common', name: '暖簾' },
    { id: 'obj:daruma', type: 'furniture', rarity: 'common', name: '達摩不倒翁', desc: '一隻眼睛還沒畫' },
    { id: 'obj:futon', type: 'furniture', rarity: 'common', name: '和室被褥' },
    { id: 'floor:tatami', type: 'floor', rarity: 'rare', name: '榻榻米' },
    { id: 'wall:shoji', type: 'wall', rarity: 'rare', name: '紙拉門牆' },
    // Lv14 復古電玩 (retro games)
    { id: 'obj:crtdesk', type: 'furniture', rarity: 'common', name: '映像管電視遊戲機', desc: '有人玩時畫面上的小人會跑跳' },
    { id: 'obj:pinball', type: 'furniture', rarity: 'rare', name: '彈珠台', desc: '燈一圈一圈地跑' },
    { id: 'obj:cartshelf', type: 'furniture', rarity: 'common', name: '卡帶收藏櫃' },
    { id: 'obj:clawmachine', type: 'furniture', rarity: 'rare', name: '夾娃娃機', desc: '夾子在娃娃上面晃來晃去' },
    { id: 'obj:handhelds', type: 'furniture', rarity: 'common', name: '掌機展示櫃' },
    { id: 'obj:joysticklamp', type: 'furniture', rarity: 'common', name: '搖桿造型燈', desc: '晚上紅球會亮' },
    { id: 'obj:pixelposter', type: 'furniture', rarity: 'common', name: '像素勇者海報' },
    { id: 'obj:airhockey', type: 'furniture', rarity: 'rare', name: '桌上曲棍球', desc: '冰球一直來回滑' },
    { id: 'obj:retropc', type: 'furniture', rarity: 'common', name: '復古電腦', desc: '綠色的字一行行冒出來' },
    { id: 'floor:arcade', type: 'floor', rarity: 'rare', name: '遊樂場地毯' },
    // Lv15 樂團 (the band)
    { id: 'obj:drumkit', type: 'furniture', rarity: 'rare', name: '爵士鼓', desc: '有人打鼓時銅鈸會震' },
    { id: 'obj:electricguitar', type: 'furniture', rarity: 'common', name: '電吉他與音箱' },
    { id: 'obj:synthkeys', type: 'furniture', rarity: 'common', name: '合成器鍵盤', desc: '有人彈的時候燈會跑' },
    { id: 'obj:vinylwall', type: 'furniture', rarity: 'common', name: '黑膠唱片牆' },
    { id: 'obj:vocalmic', type: 'furniture', rarity: 'common', name: '復古麥克風' },
    { id: 'obj:speakerstack', type: 'furniture', rarity: 'rare', name: '音箱塔', desc: '低音喇叭跟著節奏震' },
    { id: 'obj:stagelight', type: 'furniture', rarity: 'rare', name: '舞台燈架', desc: '晚上打出紅藍黃三色光' },
    { id: 'obj:gigposter', type: 'furniture', rarity: 'common', name: '演唱會海報' },
    { id: 'obj:cajon', type: 'furniture', rarity: 'common', name: '木箱鼓' },
    { id: 'wall:slats', type: 'wall', rarity: 'rare', name: '木條吸音牆' },
    // Lv16 海邊度假 (beach holiday)
    { id: 'obj:hammock', type: 'furniture', rarity: 'rare', name: '條紋吊床', desc: '微微地晃' },
    { id: 'obj:sandcastle', type: 'furniture', rarity: 'common', name: '沙堡' },
    { id: 'obj:lifebuoy', type: 'furniture', rarity: 'common', name: '救生圈' },
    { id: 'obj:cooler', type: 'furniture', rarity: 'common', name: '冰桶' },
    { id: 'obj:juicecart', type: 'furniture', rarity: 'rare', name: '果汁攤車' },
    { id: 'obj:beachtoys', type: 'furniture', rarity: 'common', name: '沙灘玩具' },
    { id: 'obj:driftwoodtable', type: 'furniture', rarity: 'common', name: '漂流木邊桌' },
    { id: 'obj:footshower', type: 'furniture', rarity: 'common', name: '沖腳水龍頭', desc: '一直在滴水' },
    { id: 'obj:seawindow', type: 'furniture', rarity: 'rare', name: '海景窗', desc: '浪會打上來，晚上看得到月亮' },
    { id: 'floor:boardwalk', type: 'floor', rarity: 'rare', name: '白木棧板' },
    // Lv17 森林小屋 (forest cabin)
    { id: 'obj:woodstove', type: 'furniture', rarity: 'rare', name: '鑄鐵柴爐', desc: '爐火一直在跳' },
    { id: 'obj:rockingchair', type: 'furniture', rarity: 'common', name: '搖椅' },
    { id: 'obj:wallcanoe', type: 'furniture', rarity: 'rare', name: '掛牆獨木舟' },
    { id: 'obj:jamshelf', type: 'furniture', rarity: 'common', name: '果醬櫃' },
    { id: 'obj:stumptable', type: 'furniture', rarity: 'common', name: '樹墩桌' },
    { id: 'obj:toadstoollamp', type: 'furniture', rarity: 'common', name: '蘑菇燈', desc: '晚上會亮' },
    { id: 'obj:cabinbed', type: 'furniture', rarity: 'common', name: '拼布木床' },
    { id: 'obj:fishinggear', type: 'furniture', rarity: 'common', name: '釣具桶' },
    { id: 'obj:choppingblock', type: 'furniture', rarity: 'common', name: '劈柴墩' },
    { id: 'wall:pine', type: 'wall', rarity: 'rare', name: '松木板牆' },
    // Lv18 科幻太空 (space station)
    { id: 'obj:navconsole', type: 'furniture', rarity: 'rare', name: '導航控制台', desc: '星圖上的小船一直在繞' },
    { id: 'obj:cryopod', type: 'furniture', rarity: 'rare', name: '冬眠艙', desc: '裡面有人在睡' },
    { id: 'obj:rocketmodel', type: 'furniture', rarity: 'common', name: '火箭模型' },
    { id: 'obj:spacesuit', type: 'furniture', rarity: 'common', name: '太空衣架' },
    { id: 'obj:porthole', type: 'furniture', rarity: 'rare', name: '舷窗', desc: '星星會閃' },
    { id: 'obj:robotpal', type: 'furniture', rarity: 'common', name: '小機器人', desc: '偶爾會眨眼' },
    { id: 'obj:plasmalamp', type: 'furniture', rarity: 'common', name: '電漿球燈' },
    { id: 'obj:hydroponics', type: 'furniture', rarity: 'common', name: '水耕菜架' },
    { id: 'obj:meteorite', type: 'furniture', rarity: 'common', name: '隕石展示櫃' },
    { id: 'floor:deck', type: 'floor', rarity: 'common', name: '太空甲板' },
    { id: 'wall:hull', type: 'wall', rarity: 'rare', name: '太空艙壁' },
    // Lv19 賽博龐克 (cyberpunk)
    { id: 'obj:hackerdesk', type: 'furniture', rarity: 'rare', name: '駭客工作台', desc: '程式碼一直在跑' },
    { id: 'obj:cyberbike', type: 'furniture', rarity: 'rare', name: '霓虹機車', desc: '車底會發光' },
    { id: 'obj:holokoi', type: 'furniture', rarity: 'common', name: '全息錦鯉', desc: '光做的錦鯉在游' },
    { id: 'obj:rainwindow', type: 'furniture', rarity: 'rare', name: '雨夜城市窗', desc: '窗外一直在下雨' },
    { id: 'obj:graffiti', type: 'furniture', rarity: 'common', name: '街頭塗鴉' },
    { id: 'obj:fusebox', type: 'furniture', rarity: 'common', name: '配電箱' },
    { id: 'obj:drone', type: 'furniture', rarity: 'common', name: '小無人機' },
    { id: 'obj:fiberplant', type: 'furniture', rarity: 'common', name: '光纖盆栽' },
    { id: 'obj:steamvent', type: 'furniture', rarity: 'common', name: '冒煙排氣口' },
    { id: 'floor:asphalt', type: 'floor', rarity: 'common', name: '濕柏油路' },
    // Lv20 王者殿堂 (hall of kings, a prize stop)
    { id: 'obj:throne', type: 'furniture', rarity: 'legend', name: '黃金王座', desc: '坐上去就是國王' },
    { id: 'skin:king', type: 'skin', rarity: 'legend', name: '國王', desc: '王冠、王袍、紅披風' },
    // Lv21 傳說巨龍 (the dragon, a prize stop)
    { id: 'obj:sleepydragon', type: 'furniture', rarity: 'legend', name: '沉睡小龍', desc: '睡得很熟，偶爾冒一口煙' },
    { id: 'skin:dragonknight', type: 'skin', rarity: 'legend', name: '龍騎士', desc: '龍角頭盔、銀色鎧甲、綠披風' },
    // Lv22 星空天文台 (the observatory, a prize stop)
    { id: 'obj:observatory', type: 'furniture', rarity: 'legend', name: '天文台', desc: '天黑以後望遠鏡會亮' },
    { id: 'skin:astronomer', type: 'skin', rarity: 'legend', name: '天文學家', desc: '星星尖帽配星空長袍' },
    // Lv9 收藏 (a collector's things), filled out
    { id: 'obj:shipbottle', type: 'furniture', rarity: 'common', name: '瓶中船' },
    { id: 'obj:dinofossil', type: 'furniture', rarity: 'epic', name: '恐龍化石', desc: '一整副骨架' },
    { id: 'obj:mineralcase', type: 'furniture', rarity: 'rare', name: '礦石標本櫃', desc: '水晶會微微發光' },
    { id: 'obj:figureshelf', type: 'furniture', rarity: 'common', name: '公仔展示櫃' },
    { id: 'obj:stampwall', type: 'furniture', rarity: 'common', name: '郵票收藏框' },
    { id: 'obj:capsuletoy', type: 'furniture', rarity: 'rare', name: '小扭蛋機', desc: '偶爾會掉出一顆' },
    { id: 'obj:cameracase', type: 'furniture', rarity: 'rare', name: '復古相機櫃' },
    { id: 'floor:parquet', type: 'floor', rarity: 'common', name: '拼花木地板' },
    // Lv10 傳說角色 (the legend's statue)
    { id: 'obj:commanderstatue', type: 'furniture', rarity: 'legend', name: '冷酷吉米雕像', desc: '大理石刻的，披風是紅石頭' },
    // Building blocks and stairs
    { id: 'block:brick', type: 'block', rarity: 'starter', name: '磚地基' },
    { id: 'block:grass', type: 'block', rarity: 'starter', name: '草地方塊' },
    { id: 'block:room', type: 'block', rarity: 'starter', name: '室內' },
    { id: 'block:stairs', type: 'block', rarity: 'starter', name: '樓梯' },
    { id: 'block:deck', type: 'block', rarity: 'common', name: '木平台' },
    { id: 'block:loft', type: 'block', rarity: 'common', name: '閣樓' },
    { id: 'block:water', type: 'block', rarity: 'common', name: '水池' },
    { id: 'block:spiral', type: 'block', rarity: 'rare', name: '旋轉樓梯' },
    // Skies: weather only the machine gives (the room window's weather row; 'auto' brings them on some nights)
    { id: 'sky:fireflies', type: 'sky', rarity: 'rare', name: '螢火蟲', desc: '天黑了在草地上飛' },
    { id: 'sky:aurora', type: 'sky', rarity: 'epic', name: '極光', desc: '房子後面的天空亮起綠光' },
    { id: 'sky:fireworks', type: 'sky', rarity: 'epic', name: '煙火', desc: '房子後面的夜空放起煙火' },
    { id: 'sky:fullmoon', type: 'sky', rarity: 'epic', name: '滿月', desc: '房子後面升起一輪大月亮' },
    { id: 'sky:bats', type: 'sky', rarity: 'epic', name: '蝙蝠', desc: '紫色的夜空飛滿蝙蝠' },
    { id: 'sky:meteors', type: 'sky', rarity: 'epic', name: '流星雨', desc: '房子後面一顆顆流星劃過' },
    { id: 'sky:lanterns', type: 'sky', rarity: 'epic', name: '天燈夜', desc: '暖暖的天燈慢慢飄上天' },
    { id: 'sky:milkyway', type: 'sky', rarity: 'epic', name: '銀河', desc: '一整條星星橫過夜空' },
    { id: 'sky:ufo', type: 'sky', rarity: 'epic', name: '幽浮', desc: '飛碟在房子後面晃來晃去，偶爾放光' },
  ];

  // What building costs, in coins: blocks and stairs by the piece, furniture and plants by
  // rarity. Taking something away gives half back.
  const BUILD_PRICE = { starter: 3, common: 5, rare: 8, epic: 12, legend: 20 };
  const BLOCK_PRICE = { starter: 2, common: 3, rare: 4 };
  function priceOf(id) {
    if (id === 'land') return 2; // one more square of ground past the free ones: the same as the block laid on it
    if (id === 'wallpiece') return 1; // one tile's length of wall
    if (id === 'block:spiral') return 8;
    const item = ITEMS.find((i) => i.id === id);
    if (!item) return id.startsWith('block:') ? 2 : 3;
    if (item.type === 'block') return BLOCK_PRICE[item.rarity] || 2;
    return BUILD_PRICE[item.rarity] || 3;
  }

  // What an achievement counts and how far it has to get; `goal` may name another count (all the items).
  const reach = (count, goal) => ({ count, goal, test: (s) => s[count] >= (typeof goal === 'string' ? s[goal] : goal) });
  const ACHIEVEMENTS = [
    { id: 'first_turn', name: '第一個任務', desc: 'AI 夥伴做完第一件事', reward: 5, ...reach('turns', 1) },
    { id: 'turns_100', name: '做完一百件', desc: 'AI 一共做完 100 件事', reward: 20, ...reach('turns', 100) },
    { id: 'tools_1000', name: '工具狂人', desc: 'AI 一共動手 1000 次', reward: 20, ...reach('toolCalls', 1000) },
    { id: 'edits_500', name: '改檔職人', desc: '一共改了 500 次檔案', reward: 20, ...reach('edits', 500) },
    { id: 'reads_500', name: '博覽群書', desc: '一共看了 500 次檔案', reward: 15, ...reach('reads', 500) },
    { id: 'helpers_5', name: '人多好辦事', desc: '同時有 5 位小幫手', reward: 15, ...reach('maxHelpers', 5) },
    { id: 'night_owl', name: '夜貓子', desc: '凌晨 0–5 點還在上工', reward: 10, ...reach('nightTurns', 1) },
    { id: 'early_bird', name: '早起的鳥兒', desc: '早上 5–7 點就開工', reward: 10, ...reach('earlyTurns', 1) },
    { id: 'bugs_10', name: '除蟲專家', desc: '抓到 10 隻 bug', reward: 15, ...reach('bugs', 10) },
    { id: 'focus_1', name: '專注新手', desc: '完成第一個番茄鐘', reward: 5, ...reach('focus', 1) },
    { id: 'focus_25', name: '心流大師', desc: '完成 25 個番茄鐘', reward: 25, ...reach('focus', 25) },
    { id: 'streak_7', name: '全勤獎', desc: '連續 7 天上工', reward: 25, ...reach('streak', 7) },
    { id: 'collector_10', name: '收藏家', desc: '收集 10 件物品', reward: 15, ...reach('owned', 10) },
    { id: 'collector_all', name: '圖鑑完成', desc: '收集所有物品', reward: 100, ...reach('owned', 'totalItems') },
    { id: 'gacha_first', name: '第一抽', desc: '第一次招募', reward: 3, ...reach('pulls', 1) },
    { id: 'chest_10', name: '拆箱達人', desc: '打開 10 個包裹', reward: 15, ...reach('chests', 10) },
    { id: 'ufo', name: '第三類接觸', desc: '目睹 UFO 飛過', reward: 10, ...reach('ufos', 1) },
    { id: 'hours_100', name: '百小時夥伴', desc: '一起待了 100 小時', reward: 30, ...reach('activeMinutes', 6000) },
    { id: 'flow_1', name: '進入心流', desc: '同一件事專注 25 分鐘', reward: 5, ...reach('flowSessions', 1) },
    { id: 'flow_50', name: '專注職人', desc: '專心滿 25 分鐘，累積 50 次', reward: 25, ...reach('flowSessions', 50) },
    { id: 'checkin_7', name: '天天報到', desc: '連續簽到 7 天', reward: 15, ...reach('checkInBest', 7) },
  ];

  // ---- Growth: the unlock route ----
  // The team level opens the recruit machine one theme at a time and lets the ground grow wider, in a
  // straight line (no choices to optimise). A level never pays more: it only puts new things to
  // decorate with in reach. Everything not named in a stage is in the machine from Lv1. `icon` is the
  // item the route shows for the stage; `land` how far across the ground may reach from that level.
  const STAGES = [
    { level: 1, name: '起步', icon: 'obj:desk', land: 8, items: [] },
    { level: 2, name: '庭院小物', icon: 'obj:gnome', land: 10, items: ['obj:gnome', 'obj:birdhouse', 'obj:flowerbed', 'obj:sunflower', 'obj:cactus', 'obj:birch', 'obj:bamboo', 'obj:jungle'] },
    { level: 3, name: '文青書房', icon: 'obj:writingdesk', items: ['obj:writingdesk', 'obj:painting', 'obj:photowall', 'obj:candles', 'obj:guitar', 'obj:easel', 'obj:turntable', 'obj:piano', 'wall:mint', 'floor:marble'] },
    { level: 4, name: '屋頂與外牆', icon: 'block:loft', land: 12, items: ['block:loft', 'block:deck', 'block:spiral', 'obj:ivy', 'obj:windowbox', 'obj:banner', 'obj:signboard', 'obj:watertank', 'obj:antenna', 'obj:telescope', 'wall:stone'] },
    { level: 5, name: '庭院進階', icon: 'obj:swing', items: ['obj:swing', 'obj:well', 'obj:maple', 'obj:sakura', 'obj:pumpkin', 'floor:grass', 'wall:glass', 'sky:fireflies'] },
    { level: 6, name: '遊戲間', icon: 'obj:arcade', items: ['obj:arcade', 'obj:tv', 'obj:dartboard', 'obj:vending', 'obj:lavalamp', 'obj:stringlights', 'obj:neon', 'floor:neon', 'acc:headphones', 'acc:sunglasses', 'acc:vr', 'skin:droid'] },
    { level: 7, name: '水邊', icon: 'obj:fountain', land: 14, items: ['block:water', 'obj:boat', 'obj:waterfall', 'obj:aquarium', 'obj:fountain', 'obj:surfboard'] },
    { level: 8, name: '魔法與冬天', icon: 'obj:cauldron', items: ['obj:cauldron', 'obj:potions', 'floor:magic', 'acc:halo', 'obj:snowman', 'obj:kotatsu', 'obj:fireplace', 'skin:ninja', 'skin:chef', 'sky:aurora'] },
    { level: 9, name: '收藏', icon: 'obj:trophy', items: ['obj:trophy', 'skin:astronaut', 'obj:shipbottle', 'obj:dinofossil', 'obj:mineralcase', 'obj:figureshelf', 'obj:stampwall', 'obj:capsuletoy', 'obj:cameracase', 'floor:parquet'] },
    { level: 10, name: '傳說角色', icon: 'skin:commander', land: 16, items: ['skin:commander', 'obj:commanderstatue'] },
    { level: 11, name: '咖啡廳', icon: 'obj:espressobar', items: ['obj:espressobar', 'obj:grinder', 'obj:menuboard', 'obj:pastrycase', 'obj:cafetable', 'obj:beansacks', 'obj:mugshelf', 'obj:cafesign', 'obj:pourover', 'floor:checker'] },
    { level: 12, name: '溫室花園', icon: 'obj:monstera', items: ['obj:plantwall', 'obj:wateringcan', 'obj:pottingbench', 'obj:monstera', 'obj:orchids', 'obj:seedlings', 'obj:terrarium', 'obj:tomatoes', 'obj:flowercart', 'obj:fernstand', 'obj:succulents', 'obj:lemontree', 'obj:birdofparadise', 'obj:herbbox', 'wall:trellis'] },
    { level: 13, name: '和風', icon: 'obj:bonsai', items: ['obj:chabudai', 'obj:bonsai', 'obj:andon', 'obj:kakejiku', 'obj:toro', 'obj:tsukubai', 'obj:noren', 'obj:daruma', 'obj:futon', 'floor:tatami', 'wall:shoji'] },
    { level: 14, name: '復古電玩', icon: 'obj:crtdesk', items: ['obj:crtdesk', 'obj:pinball', 'obj:cartshelf', 'obj:clawmachine', 'obj:handhelds', 'obj:joysticklamp', 'obj:pixelposter', 'obj:airhockey', 'obj:retropc', 'floor:arcade'] },
    { level: 15, name: '樂團', icon: 'obj:drumkit', items: ['obj:drumkit', 'obj:electricguitar', 'obj:synthkeys', 'obj:vinylwall', 'obj:vocalmic', 'obj:speakerstack', 'obj:stagelight', 'obj:gigposter', 'obj:cajon', 'wall:slats', 'skin:rockstar'] },
    { level: 16, name: '海邊度假', icon: 'obj:hammock', items: ['obj:hammock', 'obj:sandcastle', 'obj:lifebuoy', 'obj:cooler', 'obj:juicecart', 'obj:beachtoys', 'obj:driftwoodtable', 'obj:footshower', 'obj:seawindow', 'floor:boardwalk'] },
    { level: 17, name: '森林小屋', icon: 'obj:woodstove', items: ['obj:woodstove', 'obj:rockingchair', 'obj:wallcanoe', 'obj:jamshelf', 'obj:stumptable', 'obj:toadstoollamp', 'obj:cabinbed', 'obj:fishinggear', 'obj:choppingblock', 'wall:pine'] },
    { level: 18, name: '科幻太空', icon: 'obj:rocketmodel', items: ['sky:ufo', 'obj:navconsole', 'obj:cryopod', 'obj:rocketmodel', 'obj:spacesuit', 'obj:porthole', 'obj:robotpal', 'obj:plasmalamp', 'obj:hydroponics', 'obj:meteorite', 'floor:deck', 'wall:hull'] },
    { level: 19, name: '賽博龐克', icon: 'obj:cyberbike', items: ['obj:hackerdesk', 'obj:cyberbike', 'obj:holokoi', 'obj:rainwindow', 'obj:graffiti', 'obj:fusebox', 'obj:drone', 'obj:fiberplant', 'obj:steamvent', 'floor:asphalt'] },
    { level: 20, name: '王者殿堂', icon: 'obj:throne', items: ['obj:throne', 'skin:king'] },
    { level: 21, name: '傳說巨龍', icon: 'obj:sleepydragon', items: ['obj:sleepydragon', 'skin:dragonknight'] },
    { level: 22, name: '星空天文台', icon: 'obj:observatory', items: ['obj:observatory', 'skin:astronomer', 'sky:meteors', 'sky:milkyway'] },
  ];
  const TOP_LEVEL = STAGES[STAGES.length - 1].level;
  // The level an item goes into the recruit machine at.
  const unlockLevel = (id) => STAGES.find((s) => s.items.includes(id))?.level || 1;
  // The stage a level opens (null for levels that open nothing).
  const stageAt = (level) => STAGES.find((s) => s.level === level) || null;
  // How far across the ground may reach at a level.
  const landMaxFor = (level) => STAGES.reduce((n, s) => (s.land && s.level <= level ? s.land : n), STAGES[0].land);
  // What the recruit machine can give at a level: weighted items unlocked by then.
  const poolFor = (level) => ITEMS.filter((i) => RARITY[i.rarity].weight > 0 && unlockLevel(i.id) <= level);

  // ---- Festivals ----
  // Each festival has a set of things in the recruit machine. They stay in it all year; while its days run
  // the 招募 page shows the festival, and EVENT_SHARE of pulls come from what of its set you don't have
  // yet, until you have it all. Out of their own days all the festivals' things together are only
  // OFF_SEASON_SHARE of pulls, however many sets there are, so the everyday things stay the most of it.
  // A festival's days (in the computer's own time, both ends included) are `from`..`to` (month-day; `from`
  // after `to` runs over New Year), or round a day that moves each year: `on` names it (Easter, or a date
  // of the lunar calendar from FESTIVAL_DAYS), with `before` and `after` days either side. The first in the
  // list comes first where two overlap (both run). `mark` starts the toast that says it's on.
  const EVENTS = [
    { id: 'xmas', name: '聖誕節', mark: '🎄', from: '12-01', to: '12-26', icon: 'obj:xmastree',
      items: ['obj:xmastree', 'obj:gifts', 'obj:stockings', 'obj:wreath', 'obj:candycane', 'obj:gingerbread', 'acc:santahat', 'acc:antlers', 'obj:sleigh', 'obj:nutcracker', 'obj:snowglobe', 'obj:xmaslights', 'obj:poinsettia', 'obj:cookies', 'obj:mistletoe', 'obj:reindeer', 'obj:bells', 'obj:advent', 'acc:elfhat', 'acc:earmuffs', 'skin:santa'] },
    { id: 'newyear', name: '新年', mark: '🎆', from: '12-27', to: '01-05', icon: 'sky:fireworks',
      items: ['sky:fireworks', 'obj:balloons', 'obj:champagne', 'obj:sparklers', 'obj:countdown', 'obj:discoball', 'obj:confetti', 'obj:nybanner', 'obj:djbooth', 'obj:snacks', 'obj:photobooth', 'obj:starballoons', 'obj:carpet', 'obj:velvetrope', 'obj:cake', 'obj:glowsticks', 'acc:tiara', 'acc:starglasses', 'acc:tophat', 'acc:partyhat'] },
    { id: 'valentine', name: '情人節', mark: '💝', from: '02-08', to: '02-15', icon: 'obj:heartballoons',
      items: ['obj:heartballoons', 'obj:roses', 'obj:chocolates', 'obj:rosearch', 'obj:loveseat', 'obj:candledinner', 'obj:teddy', 'obj:heartgarland', 'obj:cupid', 'obj:heartneon', 'obj:rosepetals', 'obj:macarons', 'obj:lovelock', 'obj:musicbox', 'obj:tulips', 'obj:lovebirds', 'acc:hearts', 'acc:cupidwings', 'acc:heartglasses', 'acc:flowercrown'] },
    { id: 'lunar', name: '春節', mark: '🧧', on: 'lunar', before: 7, after: 15, icon: 'obj:lanterns',
      items: ['obj:lanterns', 'sky:lanterns', 'obj:couplets', 'obj:fu', 'obj:firecrackers', 'obj:kumquat', 'obj:plumblossom', 'obj:narcissus', 'obj:candybox', 'obj:redpackets', 'obj:liondance', 'obj:palacelantern', 'obj:goldingots', 'obj:mahjong', 'obj:hotpot', 'obj:gong', 'obj:tea', 'obj:mandarins', 'acc:lionhead', 'acc:wealthhat', 'acc:buns', 'skin:tang'] },
    { id: 'easter', name: '復活節', mark: '🐣', on: 'easter', before: 10, after: 7, icon: 'obj:eggbasket',
      items: ['obj:eggbasket', 'obj:chicks', 'obj:picnic', 'obj:bigegg', 'obj:bunnystatue', 'obj:eggtree', 'obj:hyacinth', 'obj:carrots', 'obj:eggcart', 'obj:nest', 'obj:paintkit', 'obj:burrow', 'obj:springwreath', 'obj:buntings', 'obj:lamb', 'obj:carrotcake', 'obj:birdbath', 'acc:bunnyears', 'acc:eggshell', 'acc:bonnet', 'skin:bunny'] },
    { id: 'duanwu', name: '端午節', mark: '🐉', on: 'duanwu', before: 7, after: 3, icon: 'obj:dragonboat',
      items: ['obj:dragonboat', 'obj:zongzi', 'obj:sachets', 'obj:mugwort', 'obj:boatdrum', 'obj:realgar', 'obj:eggstand', 'obj:zongzipot', 'obj:dragonhead', 'obj:paddles', 'obj:raceflag', 'obj:calamus', 'obj:threads', 'obj:pavilion', 'obj:lotus', 'obj:paperfan', 'obj:koi', 'acc:dragonhorns', 'acc:racerband', 'acc:strawhat'] },
    { id: 'summer', name: '夏日祭', mark: '🎐', from: '07-10', to: '08-25', icon: 'obj:yatai',
      items: ['obj:goldfish', 'obj:windchime', 'obj:watermelon', 'obj:floatring', 'obj:yatai', 'obj:paperlanterns', 'obj:shavedice', 'obj:yoyoballoons', 'obj:taikodrum', 'obj:ringtoss', 'obj:cottoncandy', 'obj:uchiwa', 'obj:katori', 'obj:pool', 'obj:morningglory', 'obj:ramune', 'acc:foxmask', 'acc:sunhat', 'acc:snorkel', 'skin:yukata'] },
    { id: 'moon', name: '中秋節', mark: '🥮', on: 'moon', before: 10, after: 3, icon: 'sky:fullmoon',
      items: ['sky:fullmoon', 'obj:mooncakes', 'obj:pomelos', 'obj:rabbitlantern', 'obj:bbqgrill', 'obj:moonrabbit', 'obj:osmanthus', 'obj:moongate', 'obj:moonviewing', 'obj:lanternpole', 'obj:starfruitlantern', 'obj:riverlanterns', 'obj:cloudscreen', 'obj:grillskewers', 'obj:riddles', 'obj:mooncakebox', 'obj:skylantern', 'obj:moonlamp', 'acc:pomelohat', 'acc:moonhairpin'] },
    { id: 'halloween', name: '萬聖節', mark: '🎃', from: '10-15', to: '10-31', icon: 'obj:jackolanterns',
      items: ['sky:bats', 'obj:gravestone', 'obj:cobweb', 'obj:ghost', 'obj:candybowl', 'obj:jackolanterns', 'obj:skeleton', 'obj:coffin', 'obj:scarecrow', 'obj:hauntedtree', 'obj:skullcandles', 'obj:broom', 'obj:blackcat', 'obj:crystalball', 'obj:batgarland', 'acc:witchhat', 'acc:pumpkinhead', 'acc:devilhorns', 'obj:pumpkin', 'skin:vampire'] },
  ];
  // The lunar festivals' days, by year: Lunar New Year, the Dragon Boat Festival and the Mid-Autumn Festival.
  const FESTIVAL_DAYS = {
    lunar: { 2026: '02-17', 2027: '02-06', 2028: '01-26', 2029: '02-13', 2030: '02-03', 2031: '01-23', 2032: '02-11', 2033: '01-31', 2034: '02-19', 2035: '02-08' },
    duanwu: { 2026: '06-19', 2027: '06-09', 2028: '05-28', 2029: '06-16', 2030: '06-05', 2031: '06-24', 2032: '06-12', 2033: '06-01', 2034: '06-20', 2035: '06-10' },
    moon: { 2026: '09-25', 2027: '09-15', 2028: '10-03', 2029: '09-22', 2030: '09-12', 2031: '10-01', 2032: '09-19', 2033: '09-08', 2034: '09-27', 2035: '09-16' },
  };
  const EVENT_SHARE = 0.3;
  const OFF_SEASON_SHARE = 0.15;
  // Everything in some festival's set.
  const FESTIVE = new Set(EVENTS.flatMap((e) => e.items));
  const monthDay = (d) => `${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
  // Easter Sunday in year y, [month, day] (the Gregorian reckoning).
  const easter = (y) => {
    const a = y % 19;
    const b = Math.floor(y / 100);
    const c = y % 100;
    const h = (19 * a + b - Math.floor(b / 4) - Math.floor((b - Math.floor((b + 8) / 25) + 1) / 3) + 15) % 30;
    const l = (32 + 2 * (b % 4) + 2 * Math.floor(c / 4) - h - (c % 4)) % 7;
    const m = Math.floor((a + 11 * h + 22 * l) / 451);
    const n = h + l - 7 * m + 114;
    return [Math.floor(n / 31), (n % 31) + 1];
  };
  // The first and last day of a festival's run that begins in year y (local midnights), or null.
  const windowOf = (e, y) => {
    const md = (s) => s.split('-').map(Number);
    if (e.from) {
      const [fm, fd] = md(e.from);
      const [tm, td] = md(e.to);
      return [new Date(y, fm - 1, fd), new Date(e.from <= e.to ? y : y + 1, tm - 1, td)];
    }
    const day = e.on === 'easter' ? easter(y) : FESTIVAL_DAYS[e.on]?.[y] && md(FESTIVAL_DAYS[e.on][y]);
    if (!day) return null;
    return [new Date(y, day[0] - 1, day[1] - e.before), new Date(y, day[0] - 1, day[1] + e.after)];
  };
  // The festivals on at a time (most often none, now and then two), each with this run's days (`from`,
  // `to`, month-day) and the year it began.
  const eventsAt = (now = new Date()) => {
    const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
    const on = [];
    for (const e of EVENTS) {
      for (const y of [today.getFullYear() - 1, today.getFullYear()]) {
        const w = windowOf(e, y);
        if (w && today >= w[0] && today <= w[1]) on.push({ ...e, year: y, from: monthDay(w[0]), to: monthDay(w[1]) });
      }
    }
    return on;
  };
  // The chance of each rarity from a machine's pool (leaving out the boost for missing festival pieces):
  // the everyday things and what's in season (`season`, ids), and the other festivals' things together
  // at OFF_SEASON_SHARE, each by rarity weight.
  const rarityOdds = (pool, season = new Set()) => {
    const away = pool.filter((i) => FESTIVE.has(i.id) && !season.has(i.id));
    const home = pool.filter((i) => !FESTIVE.has(i.id) || season.has(i.id));
    const groups = away.length && home.length ? [[home, 1 - OFF_SEASON_SHARE], [away, OFF_SEASON_SHARE]] : [[away.length ? away : home, 1]];
    const odds = {};
    for (const [list, k] of groups) {
      const total = list.reduce((sum, i) => sum + RARITY[i.rarity].weight, 0);
      for (const i of list) if (total) odds[i.rarity] = (odds[i.rarity] || 0) + (k * RARITY[i.rarity].weight) / total;
    }
    return odds;
  };

  // Today's bonus (今日獎勵, the ring round the coin): using the computer and your AI's work fill the same
  // BONUS_POINTS a day, so a day pays the same at most whether you use AI or not. A minute at the
  // computer is a point, a job an AI finishes BONUS_PAYS.turn, every 20 tool calls one; every
  // BONUS_COIN_EVERY points a coin (the bar over your mate fills toward the next), every BONUS_XP_EVERY a
  // point of XP. Filling it pays BONUS_DONE more; after that it waits for tomorrow.
  const BONUS_POINTS = 300;
  const BONUS_COIN_EVERY = 3;
  const BONUS_XP_EVERY = 2;
  const BONUS_DONE = 10;
  const BONUS_PAYS = { active: 1, turn: 5, tool: 1 };
  // What a gain popping up over a mate says it was for ([zh, en]), by the source today's tally keeps.
  const EARN = {
    active: ['用電腦', 'At work'], flow: ['專心', 'Focus'], focus: ['番茄鐘', 'Pomodoro'], checkin: ['簽到', 'Check-in'],
    turn: ['做完了', 'Done'], tool: ['動手', 'Tools'], bug: ['抓 bug', 'Bug'], chest: ['包裹', 'Parcel'], bonus: ['今日獎勵', "Today's bonus"],
  };

  const PULL_COST = 10;
  const DUPLICATE_REFUND = 3;
  // Duplicates in a row before the next pull is sure to be something new (the 招募 page's bar).
  const DUPE_PITY = 10;

  // The character a secret name brings along (a new resident's name): the little knight answers to his game's name.
  const secretSkin = (name) => (['數字地下城', 'numberdungeon', 'numericdungeon'].includes(String(name || '').toLowerCase().replace(/\s/g, '')) ? 'knight' : null);

  // Names for pieces that only come with a blueprint (not from the recruit machine).
  const EXTRA_NAMES = { 'obj:workstation': '工作站', 'obj:holo': '全息投影', 'obj:screens': '螢幕牆', 'obj:pipes': '管線', 'block:glass': '玻璃屋' };
  const nameOf = (id) => ITEMS.find((i) => i.id === id)?.name || EXTRA_NAMES[id] || id;

  return { STATIONS, RARITY, ITEMS, ACHIEVEMENTS, STAGES, TOP_LEVEL, EARN, BONUS_POINTS, BONUS_COIN_EVERY, BONUS_XP_EVERY, BONUS_DONE, BONUS_PAYS, PULL_COST, DUPLICATE_REFUND, DUPE_PITY, EVENTS, FESTIVAL_DAYS, EVENT_SHARE, OFF_SEASON_SHARE, FESTIVE, eventsAt, rarityOdds, priceOf, nameOf, secretSkin, unlockLevel, stageAt, landMaxFor, poolFor };
});
